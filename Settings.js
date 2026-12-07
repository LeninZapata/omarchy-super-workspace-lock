.pragma library

// Ajustes de settings.json: valores por defecto y normalización. Pura (ES5):
// corre en QML y en node (tests/test-settings.mjs). Un valor desconocido o fuera
// de rango cae a su defecto; nunca lanza. Claves y valores: DATOS.md.

var SCHEMA_VERSION = 1

var DEFAULT_ALLOWED = [
  "SUPER + 1", "SUPER + 2", "SUPER + 3", "SUPER + 4", "SUPER + 5",
  "SUPER + 6", "SUPER + 7", "SUPER + 8", "SUPER + 9", "SUPER + 0",
  "SUPER + TAB", "SUPER + SPACE", "SUPER + CTRL + L"
]

var PASSWORD_MODES = ["system", "own"]
var LOCK_MODES = ["immediate", "delay"]
var DELAY_MIN = 5
var DELAY_MAX = 3600
// Inactividad (0.4.0): sin teclado ni ratón durante idleSeconds, el privado abierto se
// bloquea aunque estés dentro. idleAudio: "lock" = bloquea igual con audio sonando;
// "wait" = espera mientras suene algo. Son cadenas (no bool) porque en un workspace
// false se confundiría con «heredar» (withWorkspaceField borra el campo con false).
var IDLE_LOCK = ["off", "on"]
var IDLE_AUDIO = ["lock", "wait"]
var IDLE_MIN = 60
var IDLE_MAX = 7200
// Sin actividad, pasar a otro workspace (2026-12-07): mismos plazos que el bloqueo por
// inactividad y un workspace normal (1…10) de destino. Cadenas, por lo mismo que idleLock.
var IDLE_SWITCH = ["off", "on"]
var TARGET_MIN = 1
var TARGET_MAX = 10

function validDelay(v) {
  return typeof v === "number" && Math.floor(v) === v && v >= DELAY_MIN && v <= DELAY_MAX
}

function validIdle(v) {
  return typeof v === "number" && Math.floor(v) === v && v >= IDLE_MIN && v <= IDLE_MAX
}

function validTarget(v) {
  return typeof v === "number" && Math.floor(v) === v && v >= TARGET_MIN && v <= TARGET_MAX
}

function defaults() {
  return {
    schemaVersion: SCHEMA_VERSION,
    lockShortcut: "SUPER + CTRL + SHIFT + L",
    lockedAllowedShortcuts: DEFAULT_ALLOWED.slice(),
    defaults: { passwordMode: "system", lockMode: "immediate", delaySeconds: 60,
                idleLock: "off", idleSeconds: 900, idleAudio: "lock",
                idleSwitch: "off", idleSwitchSeconds: 300, idleSwitchTarget: 1 },
    workspaces: {}
  }
}

// Un atajo es MODS + TECLA en mayúsculas, solo letras, números y _ (va dentro de Lua).
function isChord(s) {
  return typeof s === "string" && /^\s*[A-Za-z0-9_]+(\s*\+\s*[A-Za-z0-9_]+)*\s*$/.test(s)
}

function normalize(raw) {
  var d = defaults()
  var src = (raw && typeof raw === "object" && !Array.isArray(raw)) ? raw : {}
  var out = { schemaVersion: SCHEMA_VERSION, lockShortcut: d.lockShortcut,
              lockedAllowedShortcuts: d.lockedAllowedShortcuts,
              defaults: { passwordMode: d.defaults.passwordMode, lockMode: d.defaults.lockMode,
                          delaySeconds: d.defaults.delaySeconds, idleLock: d.defaults.idleLock,
                          idleSeconds: d.defaults.idleSeconds, idleAudio: d.defaults.idleAudio,
                          idleSwitch: d.defaults.idleSwitch, idleSwitchSeconds: d.defaults.idleSwitchSeconds,
                          idleSwitchTarget: d.defaults.idleSwitchTarget }, workspaces: {} }

  var sd = (src.defaults && typeof src.defaults === "object" && !Array.isArray(src.defaults)) ? src.defaults : {}
  if (PASSWORD_MODES.indexOf(sd.passwordMode) !== -1) out.defaults.passwordMode = sd.passwordMode
  if (LOCK_MODES.indexOf(sd.lockMode) !== -1) out.defaults.lockMode = sd.lockMode
  if (validDelay(sd.delaySeconds)) out.defaults.delaySeconds = sd.delaySeconds
  if (IDLE_LOCK.indexOf(sd.idleLock) !== -1) out.defaults.idleLock = sd.idleLock
  if (validIdle(sd.idleSeconds)) out.defaults.idleSeconds = sd.idleSeconds
  if (IDLE_AUDIO.indexOf(sd.idleAudio) !== -1) out.defaults.idleAudio = sd.idleAudio
  if (IDLE_SWITCH.indexOf(sd.idleSwitch) !== -1) out.defaults.idleSwitch = sd.idleSwitch
  if (validIdle(sd.idleSwitchSeconds)) out.defaults.idleSwitchSeconds = sd.idleSwitchSeconds
  if (validTarget(sd.idleSwitchTarget)) out.defaults.idleSwitchTarget = sd.idleSwitchTarget

  if (src.lockShortcut === "" || isChord(src.lockShortcut)) out.lockShortcut = src.lockShortcut

  if (Array.isArray(src.lockedAllowedShortcuts)) {
    var list = []
    for (var i = 0; i < src.lockedAllowedShortcuts.length; i++) {
      var c = src.lockedAllowedShortcuts[i]
      if (isChord(c) && list.indexOf(c) === -1) list.push(c)
    }
    out.lockedAllowedShortcuts = list
  }

  var ws = (src.workspaces && typeof src.workspaces === "object" && !Array.isArray(src.workspaces)) ? src.workspaces : {}
  for (var key in ws) {
    var id = parseInt(key, 10)
    if (!(id > 0) || String(id) !== String(key)) continue
    var entry = ws[key]
    if (!entry || typeof entry !== "object" || Array.isArray(entry)) continue
    // Un campo ausente es «heredar» de defaults; solo se guarda lo que difiere.
    var clean = {}
    if (entry.private === true) clean.private = true
    if (PASSWORD_MODES.indexOf(entry.passwordMode) !== -1) clean.passwordMode = entry.passwordMode
    if (LOCK_MODES.indexOf(entry.lockMode) !== -1) clean.lockMode = entry.lockMode
    if (validDelay(entry.delaySeconds)) clean.delaySeconds = entry.delaySeconds
    if (IDLE_LOCK.indexOf(entry.idleLock) !== -1) clean.idleLock = entry.idleLock
    if (validIdle(entry.idleSeconds)) clean.idleSeconds = entry.idleSeconds
    if (IDLE_AUDIO.indexOf(entry.idleAudio) !== -1) clean.idleAudio = entry.idleAudio
    if (IDLE_SWITCH.indexOf(entry.idleSwitch) !== -1) clean.idleSwitch = entry.idleSwitch
    if (validIdle(entry.idleSwitchSeconds)) clean.idleSwitchSeconds = entry.idleSwitchSeconds
    if (validTarget(entry.idleSwitchTarget)) clean.idleSwitchTarget = entry.idleSwitchTarget
    for (var k in clean) { out.workspaces[String(id)] = clean; break }
  }
  return out
}

function privateIds(settings) {
  var ids = []
  for (var key in settings.workspaces)
    if (settings.workspaces[key].private) ids.push(parseInt(key, 10))
  return ids.sort(function(a, b) { return a - b })
}

// Devuelve un objeto de ajustes NUEVO con un campo del workspace cambiado.
// value null/undefined = «heredar» (se borra el campo).
function withWorkspaceField(settings, id, field, value) {
  var out = normalize(settings)
  var key = String(id)
  var entry = {}
  var cur = out.workspaces[key] || {}
  for (var k in cur) entry[k] = cur[k]
  if (value === null || value === undefined || value === false) delete entry[field]
  else entry[field] = value
  out.workspaces[key] = entry
  out = normalize(out)
  return out
}

function withPrivate(settings, id, value) {
  return withWorkspaceField(settings, id, "private", value ? true : null)
}

// Lista de atajos permitidos con uno añadido o quitado (sin repetir, normalizada).
function withAllowed(settings, chord, add) {
  var out = normalize(settings)
  var list = out.lockedAllowedShortcuts.filter(function(c) { return c !== chord })
  if (add && isChord(chord)) list.push(chord)
  out.lockedAllowedShortcuts = list
  return normalize(out)
}

// Configuración efectiva de un workspace: lo suyo o, si falta, lo de defaults.
function effective(settings, id) {
  var s = normalize(settings)
  var w = s.workspaces[String(id)] || {}
  return {
    private: w.private === true,
    passwordMode: w.passwordMode || s.defaults.passwordMode,
    lockMode: w.lockMode || s.defaults.lockMode,
    delaySeconds: w.delaySeconds || s.defaults.delaySeconds,
    idleLock: w.idleLock || s.defaults.idleLock,
    idleSeconds: w.idleSeconds || s.defaults.idleSeconds,
    idleAudio: w.idleAudio || s.defaults.idleAudio,
    idleSwitch: w.idleSwitch || s.defaults.idleSwitch,
    idleSwitchSeconds: w.idleSwitchSeconds || s.defaults.idleSwitchSeconds,
    idleSwitchTarget: w.idleSwitchTarget || s.defaults.idleSwitchTarget
  }
}

// { id: segundos } de los privados con retardo efectivo (para Core.focusChanged).
function delays(settings) {
  var out = {}
  var ids = privateIds(normalize(settings))
  for (var i = 0; i < ids.length; i++) {
    var e = effective(settings, ids[i])
    if (e.lockMode === "delay") out[String(ids[i])] = e.delaySeconds
  }
  return out
}

// { id: { seconds, audio } } de los privados con bloqueo por inactividad (para Core.idleDue).
function idleTargets(settings) {
  var out = {}
  var ids = privateIds(normalize(settings))
  for (var i = 0; i < ids.length; i++) {
    var e = effective(settings, ids[i])
    if (e.idleLock === "on") out[String(ids[i])] = { seconds: e.idleSeconds, audio: e.idleAudio }
  }
  return out
}

// { id: { seconds, target } } de los privados que, sin actividad, pasan a otro workspace (para
// Core.switchDue). Fuera los que tienen de destino a sí mismos.
function switchTargets(settings) {
  var out = {}
  var ids = privateIds(normalize(settings))
  for (var i = 0; i < ids.length; i++) {
    var e = effective(settings, ids[i])
    if (e.idleSwitch === "on" && e.idleSwitchTarget !== ids[i])
      out[String(ids[i])] = { seconds: e.idleSwitchSeconds, target: e.idleSwitchTarget }
  }
  return out
}
