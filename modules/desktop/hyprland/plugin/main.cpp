#include <hyprland/src/Compositor.hpp>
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
#include <vector>

namespace {
using Clock = std::chrono::steady_clock;
using Seconds = std::chrono::duration<float>;

constexpr const char *vertexSource = R"(#version 300 es
void main() {
    vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
    gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
})";

constexpr const char *fragmentSource = R"(#version 300 es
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

struct Surface {
  GLuint program = 0;
  GLuint vao = 0;
  GLuint current = 0;
  GLuint captureFramebuffer = 0;
  int width = 0;
  int height = 0;
  unsigned int shaderFailures = 0;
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
  float strength = 1.9f;
  float sensitivity = 1.85f;
  float minimumBass = 0.65f;
  float decay = 0.11f;

  void setup() {
    if (const char *runtime = std::getenv("XDG_RUNTIME_DIR"))
      failurePath = std::string(runtime) + "/desktop-hyprland-shake-failed-" +
                    g_pCompositor->m_instanceSignature;
    clearShaderFailure();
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
            syncShaderFailure();
          }
          if ((shake && active()) || surfaces.contains(e.monitor->m_id))
            ctx.m_pass.add(makeUnique<EffectPass>(*this, e.monitor->m_id));
        });
    monitorRemoved = Event::bus()->m_events.monitor.removed.listen(
        [this](const PHLMONITOR &monitor) {
          staleMonitors.insert(monitor->m_id);
          syncShaderFailure();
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
    } else if (result.name != "shake") {
      return false;
    }
    if (value < minimum || value > maximum ||
        (result.name == "shake" && value != 0.0f && value != 1.0f))
      return false;
    result.value = value;
    return true;
  }

  void update(const Setting &setting) {
    const auto &name = setting.name;
    const float value = setting.value;
    const bool wasShake = shake;
    bool changed = false;
    if (name == "shake") {
      const bool next = value > 0.5f;
      changed = shake != next;
      shake = next;
    } else if (name == "strength") {
      changed = strength != value;
      strength = value;
    } else if (name == "sensitivity") {
      changed = sensitivity != value;
      sensitivity = value;
    } else if (name == "minimumBass") {
      changed = minimumBass != value;
      minimumBass = value;
    } else if (name == "decay") {
      changed = decay != value;
      decay = value;
    }
    if (!changed)
      return;
    if (!wasShake && shake) {
      for (auto &entry : surfaces)
        entry.second.shaderFailures = 0;
      syncShaderFailure();
    }
    if (!shake) {
      for (auto &entry : surfaces)
        entry.second.shaderFailures = 0;
      syncShaderFailure();
      impacts.fill({});
      bassBaseline = 0.0f;
      lastBassEnergy = 0.0f;
      lastBeat = {};
    }
    if (shake && audioFd < 0)
      connectAudio();
    else if (!shake && audioFd >= 0)
      disconnectAudio();
    scheduleFrames();
  }

  bool draw(MONITORID monitorId) {
    if (!shake || !active()) {
      const auto it = surfaces.find(monitorId);
      if (it != surfaces.end() && it->second.shaderFailures < 3) {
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
      syncShaderFailure();
      surface.width = viewport[2];
      surface.height = viewport[3];
    }
    if (surface.shaderFailures >= 3)
      return false;
    if (!surface.program) {
      surface.program = createProgram(fragmentSource);
      if (!surface.program) {
        ++surface.shaderFailures;
        if (surface.shaderFailures < 3)
          scheduleFrame(monitorId);
        else
          reportShaderFailure();
        return false;
      }
      surface.shaderFailures = 0;
      glGenVertexArrays(1, &surface.vao);
    }

    const auto now = Clock::now();
    float x = 0.0f, y = 0.0f;
    constexpr double twoPi = 6.283185307179586;
    for (const auto &impact : impacts) {
      if (impact.at == Clock::time_point{})
        continue;
      const float age = Seconds(now - impact.at).count();
      if (age < 0.0f || age > 5.0f * decay)
        continue;
      const float amplitude = impact.power * std::exp(-age / decay);
      x += 8.0f * amplitude * std::sin(age * twoPi * 11.5);
      y += 5.0f * amplitude * std::sin(age * twoPi * 14.0);
    }
    x = std::clamp(x * strength, -14.0f * strength, 14.0f * strength);
    y = std::clamp(y * strength, -9.0f * strength, 9.0f * strength);

    GLint previousProgram = 0, previousVAO = 0, previousActiveTexture = 0;
    GLint previousTexture = 0, framebuffer = 0, previousReadFramebuffer = 0;
    glGetIntegerv(GL_CURRENT_PROGRAM, &previousProgram);
    glGetIntegerv(GL_VERTEX_ARRAY_BINDING, &previousVAO);
    glGetIntegerv(GL_ACTIVE_TEXTURE, &previousActiveTexture);
    glActiveTexture(GL_TEXTURE0);
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &previousTexture);
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &framebuffer);
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &previousReadFramebuffer);
    const GLboolean blending = glIsEnabled(GL_BLEND);
    const GLboolean scissor = glIsEnabled(GL_SCISSOR_TEST);
    glDisable(GL_BLEND);
    glDisable(GL_SCISSOR_TEST);

    bool copied = surface.current ||
                  createTexture(surface, surface.width, surface.height);
    if (copied) {
      glBindFramebuffer(GL_READ_FRAMEBUFFER, framebuffer);
      copied = glCheckFramebufferStatus(GL_READ_FRAMEBUFFER) ==
               GL_FRAMEBUFFER_COMPLETE;
      if (copied) {
        glActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_2D, surface.current);
        glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 0, 0, surface.width,
                            surface.height);
      }
    }
    glBindFramebuffer(GL_READ_FRAMEBUFFER, previousReadFramebuffer);
    if (!copied) {
      glBindTexture(GL_TEXTURE_2D, previousTexture);
      glActiveTexture(previousActiveTexture);
      if (blending)
        glEnable(GL_BLEND);
      if (scissor)
        glEnable(GL_SCISSOR_TEST);
      releaseCapture(surface);
      ++surface.shaderFailures;
      if (surface.shaderFailures < 3)
        scheduleFrame(monitorId);
      else
        reportShaderFailure();
      return false;
    }
    surface.shaderFailures = 0;

    glUseProgram(surface.program);
    glBindVertexArray(surface.vao);
    glUniform1i(glGetUniformLocation(surface.program, "currentFrame"), 0);
    glUniform2f(glGetUniformLocation(surface.program, "resolution"),
                surface.width, surface.height);
    glUniform2f(glGetUniformLocation(surface.program, "displacement"), x, y);
    glUniform2f(glGetUniformLocation(surface.program, "overscan"),
                std::abs(x) + 1.0f, std::abs(y) + 1.0f);
    glDrawArrays(GL_TRIANGLES, 0, 3);

    glBindVertexArray(previousVAO);
    glUseProgram(previousProgram);
    glBindTexture(GL_TEXTURE_2D, previousTexture);
    glActiveTexture(previousActiveTexture);
    if (blending)
      glEnable(GL_BLEND);
    if (scissor)
      glEnable(GL_SCISSOR_TEST);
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

  void syncShaderFailure() {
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

  static bool createTexture(Surface &surface, int width, int height) {
    glGenTextures(1, &surface.current);
    if (!surface.current)
      return false;
    glBindTexture(GL_TEXTURE_2D, surface.current);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, width, height, 0, GL_RGBA,
                 GL_UNSIGNED_BYTE, nullptr);

    glGenFramebuffers(1, &surface.captureFramebuffer);
    if (!surface.captureFramebuffer)
      return false;
    GLint previousDrawFramebuffer = 0;
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &previousDrawFramebuffer);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, surface.captureFramebuffer);
    glFramebufferTexture2D(GL_DRAW_FRAMEBUFFER, GL_COLOR_ATTACHMENT0,
                           GL_TEXTURE_2D, surface.current, 0);
    const bool complete = glCheckFramebufferStatus(GL_DRAW_FRAMEBUFFER) ==
                          GL_FRAMEBUFFER_COMPLETE;
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, previousDrawFramebuffer);
    return complete;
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

  static void release(Surface &surface) {
    if (surface.program)
      glDeleteProgram(surface.program);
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
