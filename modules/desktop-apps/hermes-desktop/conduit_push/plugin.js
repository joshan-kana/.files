/**
 * Conduit Done in Hermes Desktop.
 *
 * The plugin id is `conduit_push` on purpose: `ctx.rest` builds
 * `/api/plugins/<id>…`, so `ctx.rest('/chats/done')` reaches the installed
 * Conduit plugin's route and shares its marks with every Conduit client.
 */
import {
  Codicon,
  cn,
  haptic,
  host,
  KEYBINDS_AREA,
  PALETTE_AREA,
  queryClient,
  SESSION_ROW_AREAS,
  useQuery,
  useValue,
} from "@hermes/plugin-sdk";
import { jsx } from "react/jsx-runtime";

const ID = "conduit_push";
const DONE_PATH = "/chats/done";
const POLL_MS = 15_000;

const profileOf = (profile) => (profile || "default").trim() || "default";

const donePath = (profile) => {
  const name = profileOf(profile);
  return name === "default"
    ? DONE_PATH
    : `${DONE_PATH}?profile=${encodeURIComponent(name)}`;
};

const marksKey = (profile) => ["conduit_push", "done", profileOf(profile)];

const marksOf = (body) => {
  const ids = new Set();
  for (const mark of Array.isArray(body?.done) ? body.done : []) {
    for (const id of Array.isArray(mark?.ids) ? mark.ids : []) {
      if (typeof id === "string" && id) ids.add(id);
    }
  }
  return ids;
};

const errorText = (error) =>
  error instanceof Error ? error.message : String(error);

function useDoneMarks(ctx, profile) {
  return useQuery({
    queryKey: marksKey(profile),
    queryFn: async () => marksOf(await ctx.rest(donePath(profile))),
    refetchInterval: POLL_MS,
    refetchOnWindowFocus: true,
    retry: false,
  });
}

async function setDone(ctx, profile, ids, done) {
  const key = marksKey(profile);
  const before = queryClient.getQueryData(key);
  const next = new Set(before instanceof Set ? before : []);
  for (const id of ids) {
    if (done) next.add(id);
    else next.delete(id);
  }
  queryClient.setQueryData(key, next);
  try {
    await ctx.rest(donePath(profile), { method: "POST", body: { ids, done } });
  } catch (error) {
    queryClient.setQueryData(key, before);
    host.notify({
      kind: "error",
      message: `Conduit Done: ${errorText(error)}`,
    });
  } finally {
    void queryClient.invalidateQueries({ queryKey: key });
  }
}

function focusedTarget() {
  const stored = host.state.focusedStoredSessionId.get();
  if (!stored) return null;
  const live = host.state.focusedSessionId.get();
  return {
    profile: host.state.focusedSessionProfile.get(),
    ids: [...new Set([stored, live].filter(Boolean))],
  };
}

async function setFocusedDone(ctx, done) {
  const target = focusedTarget();
  if (!target) {
    host.notify({ kind: "info", message: "Open a chat first." });
    return;
  }
  await setDone(ctx, target.profile, target.ids, done);
}

async function toggleFocusedDone(ctx) {
  const target = focusedTarget();
  if (!target) {
    host.notify({ kind: "info", message: "Open a chat first." });
    return;
  }
  const marks = queryClient.getQueryData(marksKey(target.profile));
  const done = marks instanceof Set && marks.has(target.ids[0]);
  await setDone(ctx, target.profile, target.ids, !done);
}

function RowDoneToggle({ ctx, sessionId }) {
  const profile = useValue(host.state.profile);
  const { data: marks, isError } = useDoneMarks(ctx, profile);
  if (isError) return null;
  const done = marks instanceof Set && marks.has(sessionId);
  return jsx("span", {
    role: "button",
    "aria-label": done
      ? "Marked done in Conduit; mark not done"
      : "Mark done in Conduit",
    title: done
      ? "Done in Conduit — click to mark not done"
      : "Mark done in Conduit",
    className: cn(
      "inline-flex size-4 shrink-0 cursor-pointer items-center justify-center rounded-[2.5px] align-middle transition-opacity",
      "hover:bg-(--chrome-action-hover) hover:text-(--ui-text-primary)",
      done
        ? "text-(--ui-accent)"
        : "text-(--ui-text-quaternary) opacity-0 group-hover:opacity-100",
    ),
    onPointerDown: (event) => event.stopPropagation(),
    onClick: (event) => {
      event.preventDefault();
      event.stopPropagation();
      haptic("tap");
      void setDone(ctx, host.state.profile.get(), [sessionId], !done);
    },
    children: jsx(Codicon, {
      name: done ? "pass-filled" : "check",
      size: "0.75rem",
    }),
  });
}

export default {
  id: ID,
  name: "Conduit Done",
  description:
    "Shows and toggles Conduit's Done marks on Hermes Desktop chats.",
  register(ctx) {
    ctx.registerMany([
      {
        id: "row-done",
        area: SESSION_ROW_AREAS.trailing,
        data: {
          render: ({ sessionId }) => jsx(RowDoneToggle, { ctx, sessionId }),
        },
      },
      {
        id: "mark-done",
        area: PALETTE_AREA,
        data: {
          id: "conduit.done.mark",
          label: "Conduit: mark chat done",
          keywords: ["conduit", "done", "complete", "finish", "chat"],
          run: () => void setFocusedDone(ctx, true),
        },
      },
      {
        id: "mark-not-done",
        area: PALETTE_AREA,
        data: {
          id: "conduit.done.clear",
          label: "Conduit: mark chat not done",
          keywords: ["conduit", "done", "reopen", "progress", "chat"],
          run: () => void setFocusedDone(ctx, false),
        },
      },
      {
        id: "toggle-done",
        area: KEYBINDS_AREA,
        data: {
          id: "conduit.done.toggle",
          label: "Toggle Done in Conduit",
          category: "Conduit",
          defaults: [],
          run: () => void toggleFocusedDone(ctx),
        },
      },
    ]);
  },
};
