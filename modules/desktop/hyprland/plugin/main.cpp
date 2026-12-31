#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/desktop/view/window/WindowPresentation.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/render/Context.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <hyprland/src/render/pass/Pass.hpp>
#include <hyprland/src/render/pass/PassElement.hpp>
#include <hyprland/src/state/MonitorState.hpp>

#include <GLES3/gl3.h>
#include <fcntl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>
#include <wayland-server-core.h>

#include <algorithm>
#include <array>
#include <cerrno>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace {
using Clock = std::chrono::steady_clock;
using Seconds = std::chrono::duration<float>;

constexpr const char *vertexSource = R"(#version 300 es
void main() {
    vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
    gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
})";

// Resolve large inter-frame movements directly from local colour patches.
// The confidence field is kept across duplicate compositor frames.
constexpr const char *shakeSource = R"(#version 300 es
precision highp float;
uniform sampler2D currentFrame;
uniform vec2 resolution;
uniform vec2 displacement;
uniform vec2 overscan;
out vec4 color;
void main() {
    vec2 margin = overscan / resolution;
    vec2 uv = clamp(margin + gl_FragCoord.xy / resolution *
                    (1.0 - 2.0 * margin) + displacement / resolution,
                    vec2(0.0), vec2(1.0));
    color = texture(currentFrame, uv);
})";

constexpr const char *motionSource = R"(#version 300 es
precision highp float;
uniform sampler2D currentFrame;
uniform sampler2D previousFrame;
uniform sampler2D previousMotion;
uniform vec2 resolution;
uniform vec2 fieldResolution;
uniform float frameInterval;
uniform int hasPreviousMotion;
out vec4 motion;

float difference(vec3 a, vec3 b) {
    return dot(abs(a - b), vec3(0.299, 0.587, 0.114));
}
float patchError(vec2 uv, vec2 velocity) {
    vec2 offset = velocity / resolution;
    // Wide cardinal samples distinguish the direction of thin contours and
    // uniform circles without evaluating a dense full-screen search.
    vec2 taps[5] = vec2[5](vec2(0.0), vec2(-28.0, 0.0),
                           vec2(28.0, 0.0), vec2(0.0, -28.0),
                           vec2(0.0, 28.0));
    float error = 0.0;
    for (int tap = 0; tap < 5; ++tap) {
        vec2 point = uv + taps[tap] / resolution;
        error += difference(texture(currentFrame, point).rgb,
                            texture(previousFrame, point - offset).rgb);
    }
    return error * 0.2;
}
void main() {
    vec2 uv = gl_FragCoord.xy / fieldResolution;
    if (any(lessThan(uv, vec2(0.018))) ||
        any(greaterThan(uv, vec2(0.982)))) {
        motion = vec4(0.0, 0.0, 0.0, 1.0);
        return;
    }
    // Only solve flow where some nearby pixels actually changed. This also
    // catches thin moving outlines between flow-grid sample centres.
    float changed = 0.0;
    vec2 neighbourhood[5] = vec2[5](vec2(0.0), vec2(-8.0, 0.0),
                                     vec2(8.0, 0.0), vec2(0.0, -8.0),
                                     vec2(0.0, 8.0));
    for (int point = 0; point < 5; ++point) {
        vec2 position = uv + neighbourhood[point] / resolution;
        changed = max(changed, difference(texture(currentFrame, position).rgb,
                                           texture(previousFrame, position).rgb));
    }
    if (changed < 0.018) {
        vec4 held = hasPreviousMotion != 0
            ? texture(previousMotion, uv) : vec4(0.0);
        held.b *= exp(-frameInterval / 0.09);
        held.a = min(1.0, held.a + frameInterval / 0.12);
        motion = held;
        return;
    }
    // Search actual image correspondences instead of integrating a local
    // derivative. Thin moving contours can jump farther than their width in
    // one video frame, where differential flow is unreliable.
    vec2 directions[8] = vec2[8](
        vec2(1.0, 0.0), vec2(-1.0, 0.0),
        vec2(0.0, 1.0), vec2(0.0, -1.0),
        vec2(0.7071, 0.7071), vec2(-0.7071, 0.7071),
        vec2(0.7071, -0.7071), vec2(-0.7071, -0.7071));
    float radii[3] = float[3](8.0, 24.0, 44.0);
    float stationary = patchError(uv, vec2(0.0));
    float bestError = stationary;
    vec2 velocity = vec2(0.0);
    for (int radius = 0; radius < 3; ++radius) {
        for (int direction = 0; direction < 8; ++direction) {
            vec2 candidate = radii[radius] * directions[direction];
            float error = patchError(uv, candidate);
            if (error < bestError) {
                bestError = error;
                velocity = candidate;
            }
        }
    }
    // Use the last accepted motion as an additional correspondence candidate.
    // This prevents symmetric outlines from changing direction just because
    // another pixel patch happens to match equally well in this frame.
    vec4 priorMotion = hasPreviousMotion != 0
        ? texture(previousMotion, uv) : vec4(0.0);
    float priorInterval = clamp(frameInterval + priorMotion.a * 0.12, 0.004, 0.05);
    vec2 predicted = clamp(priorMotion.rg * priorInterval,
                           vec2(-64.0), vec2(64.0));
    if (priorMotion.b > 0.15 && length(predicted) > 0.5) {
        float predictedError = patchError(uv, predicted);
        if (predictedError < bestError + 0.018) {
            velocity = mix(velocity, predicted, 0.72 * priorMotion.b);
            bestError = min(bestError, predictedError);
        }
    }
    for (int direction = 0; direction < 8; ++direction) {
        vec2 candidate = clamp(velocity + 3.0 * directions[direction],
                               vec2(-64.0), vec2(64.0));
        float error = patchError(uv, candidate);
        if (error < bestError) {
            bestError = error;
            velocity = candidate;
        }
    }
    float improvement = (stationary - bestError) / max(0.04, stationary);
    float confidence = smoothstep(0.20, 0.65, improvement) *
                       smoothstep(0.025, 0.13, stationary) *
                       (1.0 - smoothstep(0.10, 0.25, bestError));
    // Store pixels per second, not pixels per compositor refresh. The
    // previous field tracks how long this area has held an unchanged frame.
    vec2 source = uv - velocity / resolution;
    vec4 before = hasPreviousMotion != 0
        ? texture(previousMotion, source) : vec4(0.0);
    float interval = clamp(frameInterval + before.a * 0.12, 0.004, 0.05);
    vec2 speed = clamp(velocity / interval, vec2(-4096.0), vec2(4096.0));
    motion = vec4(speed, confidence, 0.0);
})";

constexpr const char *fragmentSource = R"(#version 300 es
precision highp float;
uniform sampler2D currentFrame;
uniform sampler2D previousFrame;
uniform sampler2D motionField;
uniform vec2 resolution;
uniform vec2 displacement;
uniform vec2 overscan;
uniform float shutterDuration;
uniform int windowCount;
uniform int hasMovingWindows;
uniform vec4 windowRects[24];
uniform vec2 windowVelocity[24];
uniform vec2 windowShape[24];
out vec4 color;

vec2 bounded(vec2 offset) {
    vec2 margin = overscan / resolution;
    return clamp(margin + gl_FragCoord.xy / resolution * (1.0 - 2.0 * margin)
                 + offset / resolution, 0.0, 1.0);
}
float difference(vec3 a, vec3 b) {
    return dot(abs(a - b), vec3(0.299, 0.587, 0.114));
}
// Do not infer opacity from the bounding rectangle alone. Compositor window
// rounding and effective opacity bound the region where an ownership guess is
// safe; unknown/translucent window pixels remain unprocessed.
vec2 screenPixel(vec2 uv) {
    return vec2(uv.x * resolution.x, (1.0 - uv.y) * resolution.y);
}
bool insideWindow(int i, vec2 pixel) {
    vec4 rect = windowRects[i];
    if (any(lessThan(pixel, rect.xy)) || any(greaterThan(pixel, rect.zw)))
        return false;
    vec2 halfSize = max((rect.zw - rect.xy) * 0.5, vec2(0.0));
    vec2 center = (rect.xy + rect.zw) * 0.5;
    float rounding = clamp(windowShape[i].x, 0.0, min(halfSize.x, halfSize.y));
    vec2 corner = abs(pixel - center) - (halfSize - vec2(rounding));
    return length(max(corner, vec2(0.0))) <= rounding;
}
int ownerAt(vec2 uv) {
    vec2 pixel = screenPixel(uv);
    for (int i = 0; i < windowCount; ++i) {
        if (insideWindow(i, pixel))
            return windowShape[i].y > 0.5 ? i + 1 : -1;
    }
    return 0;
}
int movingWindowAt(vec2 uv, int owner) {
    if (owner < 0)
        return 0;
    vec2 pixel = screenPixel(uv);
    for (int i = 0; i < windowCount; ++i) {
        if (windowShape[i].y < 0.5)
            continue;
        vec2 velocity = windowVelocity[i];
        vec2 sweep = vec2(velocity.x, -velocity.y) * shutterDuration * 0.5;
        if (length(sweep) < 0.75)
            continue;
        if (!insideWindow(i, pixel) &&
            !insideWindow(i, pixel + sweep) &&
            !insideWindow(i, pixel - sweep))
            continue;
        if (owner == 0 || owner >= i + 1)
            return i + 1;
    }
    return 0;
}

void main() {
    vec2 uv = bounded(displacement);
    vec4 crisp = texture(currentFrame, uv);
    if (shutterDuration <= 0.0) {
        color = crisp;
        return;
    }
    // Exposure must also affect pixels bordering the moving object. Pixels
    // that were previously background can lie inside the shutter sweep,
    // even when their current and previous colours happen to be identical.
    // At thin features the flow-grid centre may fall on the surrounding
    // background. Evaluate nearby vectors against this precise output pixel.
    vec2 dimensions = vec2(textureSize(motionField, 0));
    // Select one coherent motion direction before averaging neighbouring
    // estimates. Opposing objects must not cancel each other's blur.
    vec2 anchorVelocity = vec2(0.0);
    float bestScore = 0.0;
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            vec2 coordinate = clamp(uv + 1.5 * vec2(x, y) / dimensions,
                                    vec2(0.0), vec2(1.0));
            vec4 estimate = texture(motionField, coordinate);
            if (estimate.b < 0.08 || length(estimate.rg) < 12.0)
                continue;
            float proximity = 1.0 / (1.0 + 0.28 * length(vec2(x, y)));
            float similarity = 1.0 - smoothstep(0.04, 0.24,
                difference(crisp.rgb, texture(currentFrame, coordinate).rgb));
            float score = estimate.b * proximity * (0.25 + 0.75 * similarity);
            if (score > bestScore) {
                bestScore = score;
                anchorVelocity = estimate.rg;
            }
        }
    }
    // Most output pixels never move. Keep the exact neighbourhood search for
    // thin features, but avoid per-window ownership checks in static regions.
    if (bestScore < 0.08 && hasMovingWindows == 0) {
        color = crisp;
        return;
    }
    int owner = ownerAt(uv);
    if (owner < 0) {
        color = crisp;
        return;
    }
    int movingWindow = hasMovingWindows != 0 ? movingWindowAt(uv, owner) : 0;
    if (bestScore < 0.08 && movingWindow == 0) {
        color = crisp;
        return;
    }
    vec2 weightedVelocity = vec2(0.0);
    float weight = 0.0;
    float tolerance = max(240.0, 0.40 * length(anchorVelocity));
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            vec2 coordinate = clamp(uv + 1.5 * vec2(x, y) / dimensions,
                                    vec2(0.0), vec2(1.0));
            vec4 estimate = texture(motionField, coordinate);
            float distance = length(estimate.rg - anchorVelocity);
            float agreement = 1.0 - smoothstep(tolerance, tolerance * 1.5,
                                               distance);
            float proximity = 1.0 / (1.0 + 0.28 * length(vec2(x, y)));
            float sampleWeight = estimate.b * proximity * agreement;
            weightedVelocity += estimate.rg * sampleWeight;
            weight += sampleWeight;
        }
    }
    vec2 velocity = weight > 0.08 ? weightedVelocity / weight : anchorVelocity;
    float confidence = smoothstep(0.08, 0.55, weight) *
                       smoothstep(20.0, 220.0, length(velocity));
    if (movingWindow > 0) {
        // Optical flow already includes the window translation in the
        // composited image. Use it when reliable; otherwise fall back to the
        // compositor's exact motion, especially at the swept window edge.
        if (ownerAt(uv) != movingWindow || confidence < 0.40)
            velocity = windowVelocity[movingWindow - 1];
        confidence = 1.0;
    }
    if (confidence < 0.08) {
        color = crisp;
        return;
    }
    // Motion-compensated shutter exposure uses colours from the current
    // image only. Previous-frame pixels are never overlaid on new content.
    vec2 travel = velocity * shutterDuration / resolution;
    vec3 sum = vec3(0.0);
    float totalWeight = 0.0;
    // Centre the virtual shutter around the displayed frame. A one-sided
    // trail leaves a moving object's leading edge unnaturally sharp.
    for (int sampleIndex = 0; sampleIndex <= 12; ++sampleIndex) {
        float phase = float(sampleIndex) / 12.0 - 0.5;
        vec2 position = uv + travel * phase;
        int sampleOwner = ownerAt(position);
        if (any(lessThan(position, vec2(0.0))) ||
            any(greaterThan(position, vec2(1.0))) ||
            sampleOwner < 0 ||
            (movingWindow > 0 ? (sampleOwner > 0 && sampleOwner < movingWindow)
                              : sampleOwner != owner))
            continue;
        sum += texture(currentFrame, position).rgb;
        totalWeight += 1.0;
    }
    color = vec4(mix(crisp.rgb, sum / totalWeight, confidence), crisp.a);
})";

struct Surface {
  GLuint shakeProgram = 0;
  GLuint program = 0;
  GLuint motionProgram = 0;
  GLuint motionFramebuffer = 0;
  GLuint motionTexture = 0;
  GLuint previousMotion = 0;
  bool validMotion = false;
  int motionWidth = 0;
  int motionHeight = 0;
  GLuint vao = 0;
  GLuint current = 0;
  GLuint captureFramebuffer = 0;
  GLuint previous = 0;
  GLuint previousFramebuffer = 0;
  int width = 0;
  int height = 0;
  Clock::time_point lastFrame{};
  bool validHistory = false;
  bool historyWasShaken = false;
  unsigned int shaderFailures = 0;
  unsigned int shakeFailures = 0;
  struct WindowTrace {
    Vector2D position;
    Vector2D velocity;
    Clock::time_point lastMove{};
  };
  std::map<const Desktop::View::CWindow *, WindowTrace> windowPositions;
};

class Effect;

class EffectPass : public IPassElement {
public:
  EffectPass(Effect &owner, MONITORID id) : owner(owner), id(id) {}
  std::vector<UP<IPassElement>> draw(Render::CRenderContext &) override;
  bool needsLiveBlur(Render::CRenderContext &) override { return false; }
  bool needsPrecomputeBlur(Render::CRenderContext &) override { return false; }
  const char *passName() override { return "Desktop compositor extensions"; }
  ePassElementType type() override { return EK_CUSTOM; }
  bool disableSimplification(Render::CRenderContext &) override { return true; }
  bool requiresFullDamage(Render::CRenderContext &) override { return true; }
  bool undiscardable(Render::CRenderContext &) override { return true; }

private:
  Effect &owner;
  MONITORID id;
};

class Effect {
public:
  CHyprSignalListener stageListener;
  CHyprSignalListener monitorRemoved;
  bool shake = false;
  bool blur = false;
  float strength = 1.9f;
  float sensitivity = 1.85f;
  float minimumBass = 0.65f;
  float decay = 0.11f;
  float exposure = 0.55f;

  void setup() {
    if (const char *runtime = std::getenv("XDG_RUNTIME_DIR")) {
      failurePath = std::string(runtime) + "/desktop-hyprland-blur-failed-" +
                    g_pCompositor->m_instanceSignature;
      shakeFailurePath = std::string(runtime) +
                         "/desktop-hyprland-shake-failed-" +
                         g_pCompositor->m_instanceSignature;
    }
    clearShaderFailure();
    clearShakeFailure();
    listenControls();
    stageListener = Event::bus()->m_events.render.stage.listen(
        [this](const Event::SRenderStageEvent &e) {
          if (e.stage != RENDER_LAST_MOMENT || !e.context || !e.monitor)
            return;
          auto &ctx = e.context->get();
          if (ctx.m_mode != Render::RENDER_MODE_NORMAL || ctx.readOnlyEffects())
            return;
          if (!staleMonitors.empty()) {
            for (const auto id : staleMonitors) {
              auto it = surfaces.find(id);
              if (it != surfaces.end()) {
                release(it->second);
                surfaces.erase(it);
              }
            }
            staleMonitors.clear();
            syncShakeFailure();
            syncBlurFailure();
          }
          if ((shake && active()) || (blur && exposure > 0.0f) ||
              surfaces.contains(e.monitor->m_id))
            ctx.m_pass.add(makeUnique<EffectPass>(*this, e.monitor->m_id));
        });
    monitorRemoved = Event::bus()->m_events.monitor.removed.listen(
        [this](const PHLMONITOR &monitor) {
          staleMonitors.insert(monitor->m_id);
          syncShakeFailure();
          syncBlurFailure();
          scheduleFrames();
        });
    retry = wl_event_loop_add_timer(
        g_pCompositor->m_wlEventLoop,
        [](void *data) -> int {
          auto &self = *static_cast<Effect *>(data);
          self.connectAudio();
          return 0;
        },
        this);
  }

  void shutdown() {
    clearShaderFailure();
    clearShakeFailure();
    disconnectAudio();
    disconnectControls();
    if (retry) {
      wl_event_source_remove(retry);
      retry = nullptr;
    }
    stageListener.reset();
    monitorRemoved.reset();
    staleMonitors.clear();
    for (auto &entry : surfaces)
      release(entry.second);
    surfaces.clear();
  }

  struct Setting {
    std::string name;
    float value = 0.0f;
  };

  static bool parseSetting(std::string_view text, Setting &result) {
    const auto separator = text.find(' ');
    if (separator == std::string_view::npos || separator == 0 ||
        separator + 1 >= text.size())
      return false;
    result.name = std::string(text.substr(0, separator));
    const auto raw = std::string(text.substr(separator + 1));
    char *end = nullptr;
    const float value = std::strtof(raw.c_str(), &end);
    if (!std::isfinite(value) || end == raw.c_str() || *end != 0)
      return false;
    float minimum = 0.0f, maximum = 1.0f;
    if (result.name == "strength") {
      minimum = 0.15f;
      maximum = 5.0f;
    } else if (result.name == "sensitivity") {
      minimum = 0.4f;
      maximum = 3.0f;
    } else if (result.name == "minimumBass") {
      minimum = 0.1f;
      maximum = 0.95f;
    } else if (result.name == "decay") {
      minimum = 0.05f;
      maximum = 0.5f;
    } else if (result.name != "exposure" && result.name != "shake" &&
               result.name != "blur") {
      return false;
    }
    if (value < minimum || value > maximum ||
        ((result.name == "shake" || result.name == "blur") && value != 0.0f &&
         value != 1.0f))
      return false;
    result.value = value;
    return true;
  }

  void update(const Setting &setting) {
    const auto &name = setting.name;
    const float value = setting.value;
    const bool wasShake = shake;
    const bool wasBlur = blur;
    bool changed = false;
    if (name == "shake") {
      const bool next = value > 0.5f;
      changed = shake != next;
      shake = next;
    } else if (name == "blur") {
      const bool next = value > 0.5f;
      changed = blur != next;
      blur = next;
    } else if (name == "strength") {
      const float next = std::clamp(value, 0.15f, 5.0f);
      changed = strength != next;
      strength = next;
    } else if (name == "sensitivity") {
      const float next = std::clamp(value, 0.4f, 3.0f);
      changed = sensitivity != next;
      sensitivity = next;
    } else if (name == "minimumBass") {
      const float next = std::clamp(value, 0.1f, 0.95f);
      changed = minimumBass != next;
      minimumBass = next;
    } else if (name == "decay") {
      const float next = std::clamp(value, 0.05f, 0.5f);
      changed = decay != next;
      decay = next;
    } else if (name == "exposure") {
      const float next = std::clamp(value, 0.0f, 1.0f);
      changed = exposure != next;
      exposure = next;
    }
    if (!changed)
      return;
    if (!wasShake && shake) {
      for (auto &entry : surfaces)
        entry.second.shakeFailures = 0;
      syncShakeFailure();
    }
    if (!wasBlur && blur) {
      for (auto &entry : surfaces)
        entry.second.shaderFailures = 0;
      syncBlurFailure();
    }
    if (!blur) {
      for (auto &entry : surfaces)
        entry.second.shaderFailures = 0;
      syncBlurFailure();
    }
    if (!shake) {
      for (auto &entry : surfaces)
        entry.second.shakeFailures = 0;
      syncShakeFailure();
      impacts.fill({});
      bassBaseline = 0.0f;
      lastBassEnergy = 0.0f;
      lastBeat = {};
    }
    if (shake && audioFd < 0)
      connectAudio();
    else if (!shake && audioFd >= 0)
      disconnectAudio();
    if (shake || blur || wasShake || wasBlur)
      scheduleFrames();
  }

  bool draw(MONITORID monitorId) {
    const bool requestedShake = shake && active();
    const bool requestedBlur = blur && exposure > 0.0f;
    if (!requestedShake && !requestedBlur) {
      const auto it = surfaces.find(monitorId);
      if (it != surfaces.end() && it->second.shakeFailures < 3 &&
          it->second.shaderFailures < 3) {
        release(it->second);
        surfaces.erase(it);
      }
      return false;
    }

    auto &surface = surfaces[monitorId];
    GLint viewport[4]{};
    glGetIntegerv(GL_VIEWPORT, viewport);
    if (viewport[2] <= 0 || viewport[3] <= 0)
      return false;
    if (surface.width != viewport[2] || surface.height != viewport[3]) {
      release(surface);
      syncShakeFailure();
      syncBlurFailure();
      surface.width = viewport[2];
      surface.height = viewport[3];
    }

    if (requestedShake && !surface.shakeProgram && surface.shakeFailures < 3) {
      surface.shakeProgram = createProgram(shakeSource);
      if (!surface.shakeProgram) {
        ++surface.shakeFailures;
        if (surface.shakeFailures >= 3)
          reportShakeFailure();
        else
          scheduleFrame(monitorId);
      } else {
        surface.shakeFailures = 0;
      }
    }
    if (requestedBlur && !surface.program && surface.shaderFailures < 3) {
      surface.program = createProgram(fragmentSource);
      surface.motionProgram = createProgram(motionSource);
      if (!surface.program || !surface.motionProgram) {
        releaseBlur(surface);
        ++surface.shaderFailures;
        if (surface.shaderFailures < 3)
          scheduleFrame(monitorId);
        else
          reportShaderFailure();
      } else {
        surface.shaderFailures = 0;
      }
    }
    const bool needsShake =
        requestedShake && surface.shakeProgram && surface.shakeFailures < 3;
    const bool needsHistory = requestedBlur && surface.program &&
                              surface.motionProgram &&
                              surface.shaderFailures < 3;
    if (!needsShake && !needsHistory)
      return false;
    if (!surface.vao)
      glGenVertexArrays(1, &surface.vao);
    if (!needsHistory &&
        (surface.program || surface.motionProgram || surface.previous ||
         surface.motionTexture || surface.previousMotion))
      releaseBlur(surface);

    GLint savedActiveTexture = 0, savedTexture = 0;
    glGetIntegerv(GL_ACTIVE_TEXTURE, &savedActiveTexture);
    glActiveTexture(GL_TEXTURE0);
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &savedTexture);
    bool textureReady =
        surface.current ||
        createTexture(surface.current, surface.captureFramebuffer,
                      surface.width, surface.height);
    if (textureReady && needsHistory && !surface.previous) {
      textureReady =
          createTexture(surface.previous, surface.previousFramebuffer,
                        surface.width, surface.height);
      surface.validHistory = false;
    } else if (!needsHistory && surface.previous) {
      releasePrevious(surface);
    }
    glBindTexture(GL_TEXTURE_2D, savedTexture);
    glActiveTexture(savedActiveTexture);
    if (surface.historyWasShaken != needsShake) {
      surface.validHistory = false;
      surface.validMotion = false;
      surface.historyWasShaken = needsShake;
    }

    const auto now = Clock::now();
    float x = 0.0f;
    float y = 0.0f;
    if (needsShake) {
      constexpr double twoPi = 6.283185307179586;
      for (const auto &impact : impacts) {
        if (impact.at == Clock::time_point{})
          continue;
        const float age = Seconds(now - impact.at).count();
        if (age < 0.0f || age > 5.0f * decay)
          continue;
        const float amplitude = impact.power * std::exp(-age / decay);
        // Every accepted hit begins its own damped camera response. Unrelated
        // bass does not restart or amplify it, and kicks in a series retain
        // their individual strength rather than inheriting a global phase.
        x += 8.0f * amplitude * std::sin(age * twoPi * 11.5);
        y += 5.0f * amplitude * std::sin(age * twoPi * 14.0);
      }
      x = std::clamp(x * strength, -14.0f * strength, 14.0f * strength);
      y = std::clamp(y * strength, -9.0f * strength, 9.0f * strength);
    }

    GLint oldProgram = 0, oldVAO = 0, oldActiveTexture = 0;
    GLint oldTexture0 = 0, oldTexture1 = 0, oldTexture2 = 0;
    GLint oldTexture3 = 0;
    glGetIntegerv(GL_CURRENT_PROGRAM, &oldProgram);
    glGetIntegerv(GL_VERTEX_ARRAY_BINDING, &oldVAO);
    glGetIntegerv(GL_ACTIVE_TEXTURE, &oldActiveTexture);
    glActiveTexture(GL_TEXTURE0);
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &oldTexture0);
    glActiveTexture(GL_TEXTURE1);
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &oldTexture1);
    glActiveTexture(GL_TEXTURE2);
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &oldTexture2);
    glActiveTexture(GL_TEXTURE3);
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &oldTexture3);
    GLint sourceFramebuffer = 0, oldReadFramebuffer = 0;
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &sourceFramebuffer);
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &oldReadFramebuffer);
    const GLboolean blending = glIsEnabled(GL_BLEND);
    const GLboolean scissor = glIsEnabled(GL_SCISSOR_TEST);
    glDisable(GL_BLEND);
    glDisable(GL_SCISSOR_TEST);

    // Read the current compositor framebuffer, not a previous read binding.
    bool copied = textureReady;
    if (copied) {
      glBindFramebuffer(GL_READ_FRAMEBUFFER, sourceFramebuffer);
      copied = glCheckFramebufferStatus(GL_READ_FRAMEBUFFER) ==
               GL_FRAMEBUFFER_COMPLETE;
      if (copied) {
        glActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_2D, surface.current);
        glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 0, 0, surface.width,
                            surface.height);
      }
    }
    glBindFramebuffer(GL_READ_FRAMEBUFFER, oldReadFramebuffer);
    if (!copied) {
      glActiveTexture(GL_TEXTURE3);
      glBindTexture(GL_TEXTURE_2D, oldTexture3);
      glActiveTexture(GL_TEXTURE2);
      glBindTexture(GL_TEXTURE_2D, oldTexture2);
      glActiveTexture(GL_TEXTURE1);
      glBindTexture(GL_TEXTURE_2D, oldTexture1);
      glActiveTexture(GL_TEXTURE0);
      glBindTexture(GL_TEXTURE_2D, oldTexture0);
      glActiveTexture(oldActiveTexture);
      if (blending)
        glEnable(GL_BLEND);
      if (scissor)
        glEnable(GL_SCISSOR_TEST);
      releaseCapture(surface);
      releasePrevious(surface);
      surface.validHistory = false;
      surface.validMotion = false;
      if (needsShake) {
        if (++surface.shakeFailures >= 3)
          reportShakeFailure();
        else
          scheduleFrame(monitorId);
      }
      if (needsHistory) {
        if (++surface.shaderFailures >= 3)
          reportShaderFailure();
        else
          scheduleFrame(monitorId);
      }
      return false;
    }
    if (needsShake)
      surface.shakeFailures = 0;
    if (needsHistory)
      surface.shaderFailures = 0;
    bool history = needsHistory && surface.validHistory &&
                   surface.shaderFailures < 3 &&
                   Seconds(now - surface.lastFrame).count() < 0.10f;
    bool motionPassValid = true;
    if (!history)
      surface.validMotion = false;

    std::array<float, 24 * 4> windowRects{};
    std::array<float, 24 * 2> windowVelocity{};
    std::array<float, 24 * 2> windowShape{};
    int windowCount = 0;
    bool hasMovingWindows = false;
    if (needsHistory) {
      auto previousPositions = std::move(surface.windowPositions);
      surface.windowPositions.clear();
      const auto &monitors = State::monitorState()->monitors();
      const auto monitor = std::find_if(monitors.begin(), monitors.end(),
                                        [monitorId](const PHLMONITOR &entry) {
                                          return entry->m_id == monitorId;
                                        });
      if (monitor != monitors.end()) {
        const auto &windows = Desktop::viewState()->windows();
        // Floating surfaces render above the tiled layer, regardless of the
        // insertion order of the compositor's window collection.
        for (const bool floating : {true, false}) {
          for (auto it = windows.rbegin(); it != windows.rend(); ++it) {
            const auto &window = *it;
            if (window->isFloating() != floating || !window->mapped() ||
                window->isHidden() || !window->m_workspace ||
                !window->m_workspace->visible() ||
                window->monitorID() != monitorId)
              continue;
            const auto box = window->getWindowMainSurfaceBox();
            if (box.w <= 0 || box.h <= 0)
              continue;
            const auto offset = (*monitor)->m_position;
            const auto scale = (*monitor)->m_scale;
            Surface::WindowTrace trace{box.pos(), {}, {}};
            if (const auto previous = previousPositions.find(window.get());
                previous != previousPositions.end()) {
              trace.velocity = previous->second.velocity;
              trace.lastMove = previous->second.lastMove;
              const auto distance =
                  (box.pos() - previous->second.position) * scale;
              const float frameInterval =
                  surface.lastFrame == Clock::time_point{}
                      ? 0.025f
                      : std::clamp(Seconds(now - surface.lastFrame).count(),
                                   0.004f, 0.10f);
              if (std::hypot(distance.x, distance.y) > 0.1) {
                trace.velocity = {std::clamp(float(distance.x / frameInterval),
                                             -4000.0f, 4000.0f),
                                  std::clamp(float(-distance.y / frameInterval),
                                             -4000.0f, 4000.0f)};
                trace.lastMove = now;
              } else if (trace.lastMove != Clock::time_point{}) {
                const float idle = Seconds(now - trace.lastMove).count();
                // Apply an incremental decay per frame, not the cumulative
                // elapsed time to an already-decayed velocity.
                const float fade =
                    idle < 0.12f ? std::exp(-frameInterval / 0.045f) : 0.0f;
                trace.velocity = trace.velocity * fade;
              }
            }
            surface.windowPositions.emplace(window.get(), trace);
            if (windowCount == 24)
              continue;
            windowRects[4 * windowCount + 0] = (box.x - offset.x) * scale;
            windowRects[4 * windowCount + 1] = (box.y - offset.y) * scale;
            windowRects[4 * windowCount + 2] =
                (box.x + box.w - offset.x) * scale;
            windowRects[4 * windowCount + 3] =
                (box.y + box.h - offset.y) * scale;
            windowShape[2 * windowCount] = float(
                std::max(0.0f, window->presentation().rounding()) * scale);
            windowShape[2 * windowCount + 1] =
                window->presentation().alphaTotal() >= 0.999f &&
                        window->presentation().opaque()
                    ? 1.0f
                    : 0.0f;
            if (history) {
              windowVelocity[2 * windowCount] = float(trace.velocity.x);
              windowVelocity[2 * windowCount + 1] = float(trace.velocity.y);
              hasMovingWindows |=
                  std::hypot(trace.velocity.x, trace.velocity.y) *
                      (0.030f * exposure * 0.5f) >=
                  0.75f;
            }
            ++windowCount;
          }
        }
      }
    }
    if (history) {
      if (!surface.motionTexture) {
        surface.motionWidth = std::max(1, surface.width / 8);
        surface.motionHeight = std::max(1, surface.height / 8);
        glActiveTexture(GL_TEXTURE2);
        createMotionTexture(surface.motionTexture, surface.motionWidth,
                            surface.motionHeight);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glActiveTexture(GL_TEXTURE3);
        createMotionTexture(surface.previousMotion, surface.motionWidth,
                            surface.motionHeight);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glGenFramebuffers(1, &surface.motionFramebuffer);
      }
      glBindFramebuffer(GL_DRAW_FRAMEBUFFER, surface.motionFramebuffer);
      glFramebufferTexture2D(GL_DRAW_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
                             GL_TEXTURE_2D, surface.motionTexture, 0);
      if (glCheckFramebufferStatus(GL_DRAW_FRAMEBUFFER) !=
          GL_FRAMEBUFFER_COMPLETE) {
        std::fprintf(
            stderr,
            "desktop-hyprland-plugin: half-float motion target unsupported\n");
        ++surface.shaderFailures;
        if (surface.shaderFailures >= 3)
          reportShaderFailure();
        surface.validMotion = false;
        surface.validHistory = false;
        motionPassValid = false;
        history = false;
        glBindFramebuffer(GL_DRAW_FRAMEBUFFER, sourceFramebuffer);
      }
    }
    if (history) {
      glViewport(0, 0, surface.motionWidth, surface.motionHeight);
      glUseProgram(surface.motionProgram);
      glBindVertexArray(surface.vao);
      glUniform1i(glGetUniformLocation(surface.motionProgram, "currentFrame"),
                  0);
      glUniform1i(glGetUniformLocation(surface.motionProgram, "previousFrame"),
                  1);
      glUniform1i(glGetUniformLocation(surface.motionProgram, "previousMotion"),
                  3);
      glUniform1i(
          glGetUniformLocation(surface.motionProgram, "hasPreviousMotion"),
          surface.validMotion ? 1 : 0);
      const float motionInterval =
          std::clamp(Seconds(now - surface.lastFrame).count(), 0.004f, 0.10f);
      glUniform1f(glGetUniformLocation(surface.motionProgram, "frameInterval"),
                  motionInterval);
      glActiveTexture(GL_TEXTURE3);
      glBindTexture(GL_TEXTURE_2D, surface.previousMotion);
      glActiveTexture(GL_TEXTURE0);
      glBindTexture(GL_TEXTURE_2D, surface.current);
      glActiveTexture(GL_TEXTURE1);
      glBindTexture(GL_TEXTURE_2D, surface.previous);
      glUniform2f(glGetUniformLocation(surface.motionProgram, "resolution"),
                  surface.width, surface.height);
      glUniform2f(
          glGetUniformLocation(surface.motionProgram, "fieldResolution"),
          surface.motionWidth, surface.motionHeight);
      glDrawArrays(GL_TRIANGLES, 0, 3);
      std::swap(surface.motionTexture, surface.previousMotion);
      surface.validMotion = true;
      glBindFramebuffer(GL_DRAW_FRAMEBUFFER, sourceFramebuffer);
      glViewport(viewport[0], viewport[1], viewport[2], viewport[3]);
    }
    const GLuint activeProgram = history      ? surface.program
                                 : needsShake ? surface.shakeProgram
                                              : 0;
    if (activeProgram) {
      glUseProgram(activeProgram);
      glBindVertexArray(surface.vao);
      glUniform1i(glGetUniformLocation(activeProgram, "currentFrame"), 0);
      glActiveTexture(GL_TEXTURE0);
      glBindTexture(GL_TEXTURE_2D, surface.current);
      glUniform2f(glGetUniformLocation(activeProgram, "resolution"),
                  surface.width, surface.height);
      glUniform2f(glGetUniformLocation(activeProgram, "displacement"), x, y);
      glUniform2f(glGetUniformLocation(activeProgram, "overscan"),
                  needsShake ? std::abs(x) + 1.0f : 0.0f,
                  needsShake ? std::abs(y) + 1.0f : 0.0f);

      if (history) {
        glUniform1i(glGetUniformLocation(activeProgram, "previousFrame"), 1);
        glUniform1i(glGetUniformLocation(activeProgram, "motionField"), 2);
        glActiveTexture(GL_TEXTURE2);
        glBindTexture(GL_TEXTURE_2D, surface.previousMotion);
        glActiveTexture(GL_TEXTURE1);
        glBindTexture(GL_TEXTURE_2D, surface.previous);
        glUniform1f(glGetUniformLocation(activeProgram, "shutterDuration"),
                    0.030f * exposure);
        glUniform1i(glGetUniformLocation(activeProgram, "windowCount"),
                    windowCount);
        glUniform1i(glGetUniformLocation(activeProgram, "hasMovingWindows"),
                    hasMovingWindows ? 1 : 0);
        if (windowCount > 0) {
          glUniform4fv(glGetUniformLocation(activeProgram, "windowRects[0]"),
                       windowCount, windowRects.data());
          glUniform2fv(glGetUniformLocation(activeProgram, "windowVelocity[0]"),
                       windowCount, windowVelocity.data());
          glUniform2fv(glGetUniformLocation(activeProgram, "windowShape[0]"),
                       windowCount, windowShape.data());
        }
      }
      glDrawArrays(GL_TRIANGLES, 0, 3);
    }

    glBindVertexArray(oldVAO);
    glUseProgram(oldProgram);
    glActiveTexture(GL_TEXTURE3);
    glBindTexture(GL_TEXTURE_2D, oldTexture3);
    glActiveTexture(GL_TEXTURE2);
    glBindTexture(GL_TEXTURE_2D, oldTexture2);
    glActiveTexture(GL_TEXTURE1);
    glBindTexture(GL_TEXTURE_2D, oldTexture1);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, oldTexture0);
    glActiveTexture(oldActiveTexture);
    if (blending)
      glEnable(GL_BLEND);
    if (scissor)
      glEnable(GL_SCISSOR_TEST);

    // Stop retaining failed optical-flow resources once this capability
    // has been disabled by repeated GPU target errors. Shake remains usable.
    if (surface.shaderFailures >= 3)
      releaseBlur(surface);

    if (needsHistory && motionPassValid && surface.shaderFailures < 3) {
      std::swap(surface.current, surface.previous);
      surface.lastFrame = now;
      surface.validHistory = true;
    } else if (!active()) {
      // Release shake-only history after the final decay frame.
      scheduleFrame(monitorId);
    }
    return true;
  }

  bool active() const {
    if (!shake)
      return false;
    const auto now = Clock::now();
    return std::any_of(impacts.begin(), impacts.end(),
                       [&](const Impact &impact) {
                         return impact.at != Clock::time_point{} &&
                                Seconds(now - impact.at).count() < 5.0f * decay;
                       });
  }

  static void scheduleFrames() {
    for (const auto &monitor : State::monitorState()->monitors())
      g_pHyprRenderer->damageMonitor(monitor);
  }

  static void scheduleFrame(MONITORID id) {
    const auto &monitors = State::monitorState()->monitors();
    const auto it = std::find_if(
        monitors.begin(), monitors.end(),
        [id](const PHLMONITOR &monitor) { return monitor->m_id == id; });
    if (it != monitors.end())
      g_pHyprRenderer->damageMonitor(*it);
  }

private:
  void disconnectControls() {
    for (const auto &entry : controlClients) {
      wl_event_source_remove(entry.second);
      close(entry.first);
    }
    controlClients.clear();
    controlPending.clear();
    if (controlSource) {
      wl_event_source_remove(controlSource);
      controlSource = nullptr;
    }
    if (controlFd >= 0) {
      close(controlFd);
      controlFd = -1;
    }
    if (!readyPath.empty())
      unlink(readyPath.c_str());
    readyPath.clear();
    if (controlBound)
      unlink(controlPath.c_str());
    controlBound = false;
    controlPath.clear();
  }

  void closeControlClient(int fd) {
    if (const auto it = controlClients.find(fd); it != controlClients.end()) {
      wl_event_source_remove(it->second);
      controlClients.erase(it);
    }
    controlPending.erase(fd);
    close(fd);
  }

  void readControl(int fd, uint32_t mask) {
    if (!(mask & WL_EVENT_READABLE)) {
      if (mask & (WL_EVENT_HANGUP | WL_EVENT_ERROR))
        closeControlClient(fd);
      return;
    }
    std::array<char, 2048> data{};
    const auto count = recv(fd, data.data(), data.size(), MSG_DONTWAIT);
    if (count <= 0) {
      if (count == 0 || errno != EAGAIN)
        closeControlClient(fd);
      return;
    }
    auto &request = controlPending[fd];
    request.append(data.data(), count);
    if (request.size() > 512) {
      closeControlClient(fd);
      return;
    }
    const auto newline = request.find('\n');
    if (newline == std::string::npos)
      return;
    auto commands = std::string_view(request.data(), newline);
    std::vector<Setting> parsed;
    bool valid = !commands.empty();
    while (valid && !commands.empty()) {
      const auto delimiter = commands.find(';');
      Setting setting;
      valid = parseSetting(commands.substr(0, delimiter), setting);
      if (!valid)
        break;
      parsed.push_back(std::move(setting));
      if (delimiter == std::string_view::npos)
        break;
      commands.remove_prefix(delimiter + 1);
      if (commands.empty())
        valid = false;
    }
    if (valid) {
      for (const auto &setting : parsed)
        update(setting);
    }
    const char *response = valid ? "ok\n" : "error: invalid command\n";
    (void)send(fd, response, std::strlen(response), MSG_NOSIGNAL);
    closeControlClient(fd);
  }

  void listenControls() {
    const char *runtime = std::getenv("XDG_RUNTIME_DIR");
    if (!runtime)
      return;
    controlPath = std::string(runtime) + "/desktop-hyprland-" +
                  g_pCompositor->m_instanceSignature + ".sock";
    if (controlPath.size() >= sizeof(sockaddr_un::sun_path)) {
      controlPath.clear();
      return;
    }
    controlFd = socket(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (controlFd < 0)
      return;
    sockaddr_un address{};
    address.sun_family = AF_UNIX;
    std::snprintf(address.sun_path, sizeof(address.sun_path), "%s",
                  controlPath.c_str());
    if (bind(controlFd, reinterpret_cast<const sockaddr *>(&address),
             sizeof(address)) != 0) {
      disconnectControls();
      return;
    }
    controlBound = true;
    if (chmod(controlPath.c_str(), 0600) != 0 || listen(controlFd, 8) != 0) {
      disconnectControls();
      return;
    }
    controlSource = wl_event_loop_add_fd(
        g_pCompositor->m_wlEventLoop, controlFd, WL_EVENT_READABLE,
        [](int server, uint32_t, void *data) -> int {
          auto &self = *static_cast<Effect *>(data);
          for (;;) {
            const int client =
                accept4(server, nullptr, nullptr, SOCK_NONBLOCK | SOCK_CLOEXEC);
            if (client < 0)
              break;
            auto *source = wl_event_loop_add_fd(
                g_pCompositor->m_wlEventLoop, client,
                WL_EVENT_READABLE | WL_EVENT_HANGUP | WL_EVENT_ERROR,
                [](int fd, uint32_t mask, void *userdata) -> int {
                  static_cast<Effect *>(userdata)->readControl(fd, mask);
                  return 0;
                },
                &self);
            if (source)
              self.controlClients.emplace(client, source);
            else
              close(client);
          }
          return 0;
        },
        this);
    if (!controlSource) {
      disconnectControls();
      return;
    }
    readyPath = std::string(runtime) + "/desktop-hyprland-ready-" +
                g_pCompositor->m_instanceSignature;
    if (FILE *file = std::fopen(readyPath.c_str(), "w")) {
      std::fputs("ready\n", file);
      std::fclose(file);
      chmod(readyPath.c_str(), 0600);
    }
  }

  void reportShaderFailure() {
    if (failureReported || failurePath.empty())
      return;
    if (FILE *file = std::fopen(failurePath.c_str(), "w")) {
      std::fputs("failed\n", file);
      std::fclose(file);
      failureReported = true;
    }
  }

  void clearShaderFailure() {
    if (!failurePath.empty())
      std::remove(failurePath.c_str());
    failureReported = false;
  }

  void reportShakeFailure() {
    if (shakeFailureReported || shakeFailurePath.empty())
      return;
    if (FILE *file = std::fopen(shakeFailurePath.c_str(), "w")) {
      std::fputs("failed\n", file);
      std::fclose(file);
      shakeFailureReported = true;
    }
  }

  void clearShakeFailure() {
    if (!shakeFailurePath.empty())
      std::remove(shakeFailurePath.c_str());
    shakeFailureReported = false;
  }

  void syncShakeFailure() {
    const bool failed = std::any_of(
        surfaces.begin(), surfaces.end(), [this](const auto &entry) {
          return !staleMonitors.contains(entry.first) &&
                 entry.second.shakeFailures >= 3;
        });
    if (failed)
      reportShakeFailure();
    else if (shakeFailureReported)
      clearShakeFailure();
  }

  void syncBlurFailure() {
    const bool failed = std::any_of(
        surfaces.begin(), surfaces.end(), [this](const auto &entry) {
          return !staleMonitors.contains(entry.first) &&
                 entry.second.shaderFailures >= 3;
        });
    if (failed)
      reportShaderFailure();
    else if (failureReported)
      clearShaderFailure();
  }

  static bool createTexture(GLuint &texture, GLuint &validationFramebuffer,
                            int width, int height) {
    glGenTextures(1, &texture);
    if (!texture)
      return false;
    glBindTexture(GL_TEXTURE_2D, texture);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, width, height, 0, GL_RGBA,
                 GL_UNSIGNED_BYTE, nullptr);

    glGenFramebuffers(1, &validationFramebuffer);
    if (!validationFramebuffer)
      return false;
    GLint previousDrawFramebuffer = 0;
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &previousDrawFramebuffer);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, validationFramebuffer);
    glFramebufferTexture2D(GL_DRAW_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
                           GL_TEXTURE_2D, texture, 0);
    const bool complete = glCheckFramebufferStatus(GL_DRAW_FRAMEBUFFER) ==
                          GL_FRAMEBUFFER_COMPLETE;
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, previousDrawFramebuffer);
    return complete;
  }

  static void createMotionTexture(GLuint &texture, int width, int height) {
    glGenTextures(1, &texture);
    glBindTexture(GL_TEXTURE_2D, texture);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    // Keep both positive and negative motion exact at zero. RGBA8 introduced
    // a ~32-pixel/s step and biased stationary axes into diagonal movement.
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA16F, width, height, 0, GL_RGBA,
                 GL_HALF_FLOAT, nullptr);
  }

  static GLuint compile(GLenum kind, const char *source) {
    auto shader = glCreateShader(kind);
    glShaderSource(shader, 1, &source, nullptr);
    glCompileShader(shader);
    GLint compiled = GL_FALSE;
    glGetShaderiv(shader, GL_COMPILE_STATUS, &compiled);
    if (!compiled) {
      std::array<char, 1024> details{};
      glGetShaderInfoLog(shader, details.size(), nullptr, details.data());
      std::fprintf(stderr,
                   "desktop-hyprland-plugin: shader compilation failed: %s\n",
                   details.data());
      glDeleteShader(shader);
      return 0;
    }
    return shader;
  }

  static GLuint createProgram(const char *source) {
    const auto vertex = compile(GL_VERTEX_SHADER, vertexSource);
    const auto fragment = compile(GL_FRAGMENT_SHADER, source);
    if (!vertex || !fragment) {
      if (vertex)
        glDeleteShader(vertex);
      if (fragment)
        glDeleteShader(fragment);
      return 0;
    }
    const auto program = glCreateProgram();
    glAttachShader(program, vertex);
    glAttachShader(program, fragment);
    glLinkProgram(program);
    glDeleteShader(vertex);
    glDeleteShader(fragment);
    GLint linked = GL_FALSE;
    glGetProgramiv(program, GL_LINK_STATUS, &linked);
    if (!linked) {
      std::array<char, 1024> details{};
      glGetProgramInfoLog(program, details.size(), nullptr, details.data());
      std::fprintf(stderr,
                   "desktop-hyprland-plugin: shader linking failed: %s\n",
                   details.data());
      glDeleteProgram(program);
      return 0;
    }
    return program;
  }

  static void releaseCapture(Surface &surface) {
    if (surface.captureFramebuffer)
      glDeleteFramebuffers(1, &surface.captureFramebuffer);
    if (surface.current)
      glDeleteTextures(1, &surface.current);
    surface.captureFramebuffer = 0;
    surface.current = 0;
  }

  static void releasePrevious(Surface &surface) {
    if (surface.previousFramebuffer)
      glDeleteFramebuffers(1, &surface.previousFramebuffer);
    if (surface.previous)
      glDeleteTextures(1, &surface.previous);
    surface.previousFramebuffer = 0;
    surface.previous = 0;
    surface.validHistory = false;
  }

  static void releaseBlur(Surface &surface) {
    if (surface.program)
      glDeleteProgram(surface.program);
    if (surface.motionProgram)
      glDeleteProgram(surface.motionProgram);
    if (surface.motionFramebuffer)
      glDeleteFramebuffers(1, &surface.motionFramebuffer);
    if (surface.motionTexture)
      glDeleteTextures(1, &surface.motionTexture);
    if (surface.previousMotion)
      glDeleteTextures(1, &surface.previousMotion);
    releasePrevious(surface);
    surface.program = 0;
    surface.motionProgram = 0;
    surface.motionFramebuffer = 0;
    surface.motionTexture = 0;
    surface.previousMotion = 0;
    surface.previous = 0;
    surface.validMotion = false;
    surface.validHistory = false;
    surface.windowPositions.clear();
  }

  static void release(Surface &surface) {
    releaseBlur(surface);
    if (surface.shakeProgram)
      glDeleteProgram(surface.shakeProgram);
    if (surface.vao)
      glDeleteVertexArrays(1, &surface.vao);
    releaseCapture(surface);
    surface = {};
  }

  static float field(const std::string_view line, std::string_view key) {
    const auto pos = line.find(key);
    if (pos == std::string_view::npos)
      return 0.0f;
    return std::strtof(line.data() + pos + key.size(), nullptr);
  }

  void consume(const std::string_view line) {
    const float rms = field(line, "\"rms\":");
    const float sub = field(line, "\"sub\":");
    const float bass = field(line, "\"bass\":");
    // The analyser reports logarithmically normalised energy. Require a
    // meaningful absolute bass level *and* a distinct onset. Sensitivity
    // changes detection but never magnifies weak sounds into hard hits.
    const auto now = Clock::now();
    const float elapsed =
        lastAudioFrame == Clock::time_point{}
            ? 1.0f / 60.0f
            : std::clamp(Seconds(now - lastAudioFrame).count(), 0.001f, 0.2f);
    lastAudioFrame = now;
    const float energy =
        rms < 0.0035f ? 0.0f : std::clamp(sub * 0.7f + bass * 0.3f, 0.0f, 1.0f);
    if (energy < 0.0035f) {
      bassBaseline = 0.0f;
      lastBassEnergy = 0.0f;
      return;
    }
    const float rise = energy - bassBaseline;
    const float attack = energy - lastBassEnergy;
    lastBassEnergy = energy;
    const float floorResponse = rise > 0.0f ? 0.32f : 0.055f;
    bassBaseline += rise * (1.0f - std::exp(-elapsed / floorResponse));

    const float threshold = 0.055f / std::sqrt(sensitivity);
    const float attackThreshold = 0.018f / std::sqrt(sensitivity);
    const bool ready = lastBeat == Clock::time_point{} ||
                       Seconds(now - lastBeat).count() >= 0.12f;
    if (shake && ready && energy >= minimumBass && rise >= threshold &&
        attack >= attackThreshold) {
      // Preserve the established strong-kick response without giving a hit
      // just above the bass threshold most of the maximum displacement.
      const float relative =
          std::clamp((energy - minimumBass) / 0.10f, 0.0f, 1.0f);
      const float impact = 0.15f + 0.85f * relative * (2.0f - relative);
      impacts[nextImpact] = {now, impact};
      nextImpact = (nextImpact + 1) % impacts.size();
      lastBeat = now;
      scheduleFrames();
    }
  }

  void disconnectAudio() {
    if (audioSource) {
      wl_event_source_remove(audioSource);
      audioSource = nullptr;
    }
    if (audioFd >= 0) {
      close(audioFd);
      audioFd = -1;
    }
    pending.clear();
    impacts.fill({});
    bassBaseline = 0.0f;
    lastBassEnergy = 0.0f;
    lastBeat = {};
    scheduleFrames();
    if (retry)
      wl_event_source_timer_update(retry, 0);
  }

  void connectAudio() {
    if (!shake || audioFd >= 0)
      return;
    const char *directory = std::getenv("XDG_RUNTIME_DIR");
    if (!directory)
      return;
    const std::string addressPath =
        std::string(directory) + "/desktop-shell-spectrum.sock";
    if (addressPath.size() >= sizeof(sockaddr_un::sun_path))
      return;
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (fd < 0)
      return;
    sockaddr_un address{};
    address.sun_family = AF_UNIX;
    std::snprintf(address.sun_path, sizeof(address.sun_path), "%s",
                  addressPath.c_str());
    if (connect(fd, reinterpret_cast<sockaddr *>(&address), sizeof(address)) <
        0) {
      close(fd);
      if (retry)
        wl_event_source_timer_update(retry, 1500);
      return;
    }
    audioFd = fd;
    audioSource = wl_event_loop_add_fd(
        g_pCompositor->m_wlEventLoop, audioFd,
        WL_EVENT_READABLE | WL_EVENT_HANGUP | WL_EVENT_ERROR,
        [](int, uint32_t mask, void *user) -> int {
          auto &self = *static_cast<Effect *>(user);
          if (mask & (WL_EVENT_HANGUP | WL_EVENT_ERROR)) {
            self.disconnectAudio();
            if (self.retry)
              wl_event_source_timer_update(self.retry, 1500);
            return 0;
          }
          std::array<char, 32768> buffer{};
          for (;;) {
            const auto count =
                recv(self.audioFd, buffer.data(), buffer.size(), MSG_DONTWAIT);
            if (count <= 0) {
              if (count < 0 && (errno == EAGAIN || errno == EWOULDBLOCK))
                break;
              if (count < 0 && errno == EINTR)
                continue;
              self.disconnectAudio();
              if (self.retry)
                wl_event_source_timer_update(self.retry, 1500);
              break;
            }
            self.pending.append(buffer.data(), count);
            auto end = self.pending.find('\n');
            while (end != std::string::npos) {
              self.consume(std::string_view(self.pending.data(), end));
              self.pending.erase(0, end + 1);
              end = self.pending.find('\n');
            }
            if (self.pending.size() > 32768)
              self.pending.clear();
          }
          return 0;
        },
        this);
    if (!audioSource) {
      disconnectAudio();
      if (retry)
        wl_event_source_timer_update(retry, 1500);
    }
  }

  bool controlBound = false;
  int controlFd = -1;
  wl_event_source *controlSource = nullptr;
  std::map<int, wl_event_source *> controlClients;
  std::map<int, std::string> controlPending;
  std::string controlPath;
  std::string readyPath;
  int audioFd = -1;
  wl_event_source *audioSource = nullptr;
  wl_event_source *retry = nullptr;
  std::string pending;
  struct Impact {
    Clock::time_point at{};
    float power = 0.0f;
  };
  std::array<Impact, 8> impacts{};
  std::size_t nextImpact = 0;
  float bassBaseline = 0.0f;
  float lastBassEnergy = 0.0f;
  Clock::time_point lastBeat{};
  Clock::time_point lastAudioFrame{};
  std::map<MONITORID, Surface> surfaces;
  std::set<MONITORID> staleMonitors;
  std::string failurePath;
  bool failureReported = false;
  std::string shakeFailurePath;
  bool shakeFailureReported = false;
};

std::unique_ptr<Effect> effect;

std::vector<UP<IPassElement>> EffectPass::draw(Render::CRenderContext &) {
  if (owner.draw(id) && owner.active())
    owner.scheduleFrame(id);
  return {};
}
} // namespace

APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE) {
  effect = std::make_unique<Effect>();
  effect->setup();
  return {"desktop-hyprland-plugin", "Native desktop compositor extensions",
          "joshan-kana", "0.1.0"};
}

APICALL EXPORT void PLUGIN_EXIT() {
  if (effect) {
    effect->shutdown();
    effect.reset();
  }
}
