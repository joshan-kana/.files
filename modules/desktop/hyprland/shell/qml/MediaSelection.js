function stablePlayerId(candidate) {
  return candidate
    ? candidate.desktopEntry ||
        candidate.identity ||
        (candidate.dbusName || "").split(".instance")[0]
    : "";
}

function playerId(candidate) {
  return candidate
    ? candidate.dbusName || candidate.uniqueId || candidate.identity || ""
    : "";
}

// Some players (notably VLC) export both the canonical service and an
// instance-qualified alias. Only collapse aliases with verified common
// process ownership and identical media metadata; never collapse apps by
// DesktopEntry, title or identity alone.
function distinctPlayers(players, owners) {
  const byName = new Map(players.map((player) => [player.dbusName, player]));
  return players.filter((player) => {
    const name = player.dbusName || "";
    const match = /^(.*)\.instance([0-9]+)$/.exec(name);
    if (!match) return true;
    const canonical = byName.get(match[1]);
    const pid = owners[name];
    if (
      !canonical ||
      !pid ||
      owners[match[1]] !== pid ||
      Number(match[2]) !== pid
    )
      return true;
    const left = player.metadata || {};
    const right = canonical.metadata || {};
    // The same process may expose independent playback contexts.
    const uri = left["xesam:url"];
    return !(
      uri &&
      uri === right["xesam:url"] &&
      left["mpris:trackid"] === right["mpris:trackid"] &&
      player.identity === canonical.identity &&
      player.isPlaying === canonical.isPlaying
    );
  });
}

function choosePlayer(players, sessionChoice, persistentChoice) {
  if (!players.length) return null;
  const selected = players.find(
    (candidate) =>
      playerId(candidate) === sessionChoice && sessionChoice !== "",
  );
  if (selected) return selected;
  const preferred = persistentChoice
    ? players.filter(
        (candidate) => stablePlayerId(candidate) === persistentChoice,
      )
    : [];
  if (preferred.length)
    return preferred.find((candidate) => candidate.isPlaying) || preferred[0];
  return (
    players.find((candidate) => candidate.isPlaying) ||
    players.find(
      (candidate) => candidate.trackTitle && candidate.trackTitle.length > 0,
    ) ||
    players[0]
  );
}

// MPRIS Rate must be nonzero and within the player's advertised range.
// Crossing zero is valid for a player that supports reverse playback.
function adjustedRate(rate, minRate, maxRate, delta) {
  if (
    ![rate, minRate, maxRate, delta].every(Number.isFinite) ||
    minRate >= maxRate ||
    rate === 0 ||
    rate < minRate ||
    rate > maxRate ||
    delta === 0
  )
    return rate;
  const bounded = (value) => Math.max(minRate, Math.min(maxRate, value));
  const step = (value) => Math.round(value * 100) / 100;
  let next = bounded(step(rate + delta));
  if (next === 0) next = bounded(step(rate + delta * 2));
  return next === 0 ? rate : next;
}
