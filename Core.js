.pragma library

// Máquina de estado del bloqueo: qué workspaces son privados y cuáles están
// bloqueados. Pura (ES5, sin QML): corre en QML y en node (tests/test-core.mjs).
// Cada transición devuelve un estado NUEVO; nunca muta el que recibe.

function uniq(ids) {
  var out = []
  for (var i = 0; i < ids.length; i++) {
    var id = Number(ids[i])
    if (isFinite(id) && id > 0 && out.indexOf(id) === -1) out.push(id)
  }
  return out.sort(function(a, b) { return a - b })
}

function without(ids, id) {
  return ids.filter(function(x) { return x !== id })
}

// Copia del estado con algunos campos cambiados. `pending` = { id: msLímite } de
// los privados en modo retardo que se dejaron y aún no se bloquean.
function make(state, changes) {
  var out = { privateIds: state.privateIds, lockedIds: state.lockedIds,
              previousWorkspaceId: state.previousWorkspaceId, pending: state.pending || {} }
  if (state.authModes) out.authModes = state.authModes
  for (var k in changes) out[k] = changes[k]
  return out
}

function pendingWithout(pending, ids) {
  var out = {}
  for (var k in (pending || {})) if (ids.indexOf(Number(k)) === -1) out[k] = pending[k]
  return out
}

// Al arrancar, todo privado empieza bloqueado: un reinicio no deja nada abierto.
function start(privateIds) {
  var p = uniq(privateIds || [])
  return { privateIds: p, lockedIds: p.slice(), previousWorkspaceId: -1, pending: {} }
}

function isPrivate(state, id) { return state.privateIds.indexOf(Number(id)) !== -1 }
function isLocked(state, id) { return state.lockedIds.indexOf(Number(id)) !== -1 }

// El workspace activo pasó de `fromId` a `toId`: el que se deja, si es privado, se
// bloquea; si tiene retardo (`delays[id]` en segundos), queda pendiente hasta
// nowMs + retardo. Volver a uno pendiente lo deja abierto.
function focusChanged(state, fromId, toId, nowMs, delays) {
  var from = Number(fromId), to = Number(toId)
  var locked = state.lockedIds
  var pending = pendingWithout(state.pending, [to])
  if (from > 0 && from !== to && isPrivate(state, from) && !isLocked(state, from)) {
    var d = delays ? Number(delays[from]) || 0 : 0
    if (d > 0) pending[String(from)] = (Number(nowMs) || 0) + d * 1000
    else locked = uniq(locked.concat([from]))
  }
  return make(state, { lockedIds: locked, previousWorkspaceId: to, pending: pending })
}

// Pasa el tiempo: los pendientes vencidos se bloquean.
function tick(state, nowMs) {
  var due = [], pending = {}
  for (var k in (state.pending || {})) {
    if (state.pending[k] <= nowMs) due.push(Number(k))
    else pending[k] = state.pending[k]
  }
  if (due.length === 0) return state
  return make(state, { lockedIds: uniq(state.lockedIds.concat(due)), pending: pending })
}

function hasPending(state) {
  for (var k in (state.pending || {})) return true
  return false
}

// Marcar o desmarcar privado. No bloquea al marcar: el bloqueo llega al salir.
function setPrivate(state, id, value) {
  var n = Number(id)
  var p = value ? uniq(state.privateIds.concat([n])) : without(state.privateIds, n)
  return make(state, { privateIds: p, pending: value ? state.pending : pendingWithout(state.pending, [n]) })
}

// La clave correcta quita el bloqueo de ese workspace (sigue siendo privado).
function unlockOk(state, id) {
  return make(state, { lockedIds: without(state.lockedIds, Number(id)), pending: pendingWithout(state.pending, [Number(id)]) })
}

// Los privados cambiaron fuera (settings.json recargado). Lo ya bloqueado sigue
// bloqueado aunque deje de ser privado: solo la clave lo abre.
function syncPrivate(state, ids) {
  var p = uniq(ids || [])
  var gone = []
  for (var k in (state.pending || {})) if (p.indexOf(Number(k)) === -1) gone.push(Number(k))
  return make(state, { privateIds: p, pending: pendingWithout(state.pending, gone) })
}

// Quitar `private` a un workspace bloqueado se rechaza: sería abrirlo sin clave.
function canSetPrivate(state, id, value) {
  return !!value || !isLocked(state, id)
}

// Poner o quitar la clave propia de un workspace bloqueado se rechaza (reparo de HANCORE-linux
// a la 0.4.2, #16474): desde los ajustes se cambiaría su clave sin dar ninguna y se entraría con
// la nueva. Para cambiarla, primero se desbloquea (y eso ya pide clave).
function canSetOwnPassword(state, id) {
  return id > 0 && !isLocked(state, id)
}

// Modo de clave CONGELADO al bloquear (reparo de HANCORE-linux a la 0.4.5, #16474): cambiar
// en los ajustes el modo de un workspace bloqueado —el suyo o el de Default que hereda— no
// cambia con qué clave se abre hasta desbloquearlo. `modes` = { id: "own"|"system" } con el
// modo de los ajustes de ahora; solo se mira para los que se bloquean en esta transición.
// Los que siguen bloqueados conservan el suyo; los que se abren, lo pierden.
function freezeAuth(prev, next, modes) {
  var was = prev ? prev.lockedIds : []
  var old = (prev && prev.authModes) || {}
  var out = {}
  for (var i = 0; i < next.lockedIds.length; i++) {
    var k = String(next.lockedIds[i])
    out[k] = was.indexOf(next.lockedIds[i]) !== -1 && old[k] ? old[k] : (modes && modes[k] === "own" ? "own" : "system")
  }
  return make(next, { authModes: out })
}

// Al arrancar (o recargar el plugin): los modos congelados que se guardaron en disco
// (locked.json) vuelven a los workspaces que siguen bloqueados (reparo de HANCORE-linux a la
// 0.4.6, #16474: sin esto, recargar el shell los reconstruía con los ajustes de ahora). Lo
// guardado de un workspace que ya no arranca bloqueado se descarta.
// `saved` = null: locked.json no se pudo leer (Core.readLockedModes) → se falla cerrado (0.4.8): todo
// bloqueado se abre solo con la clave del sistema (la que abre siempre) hasta desbloquearlo.
function restoreAuth(state, saved) {
  var out = {}
  for (var i = 0; i < state.lockedIds.length; i++) {
    var k = String(state.lockedIds[i])
    if (saved === null) { out[k] = "system"; continue }
    var m = saved && typeof saved === "object" ? saved[k] : undefined
    if (m === "own" || m === "system") out[k] = m
  }
  return make(state, { authModes: out })
}

// Lee el texto de locked.json: { ok, modes }. Vacío = primera vez (ok, sin nada). JSON roto,
// algo que no es un objeto o un modo desconocido = ilegible (ok: false).
function parseLockedModes(raw) {
  var t = String(raw || "").trim()
  if (t === "") return { ok: true, modes: {} }
  var d = null
  try { d = JSON.parse(t) } catch (e) { return { ok: false, modes: null } }
  if (!d || typeof d !== "object" || Array.isArray(d)) return { ok: false, modes: null }
  for (var k in d) {
    if (!(parseInt(k, 10) > 0) || (d[k] !== "own" && d[k] !== "system")) return { ok: false, modes: null }
  }
  return { ok: true, modes: d }
}

// Resultado de LEER locked.json al arrancar (0.4.9, reparo de HANCORE-linux a la 0.4.8: un fallo
// de lectura devolvía "" y pasaba por primera vez). `read` dice cómo fue la lectura: "ok" = se
// leyó y manda el texto · "missing" = el archivo no existe = primera vez · cualquier otra cosa
// (sin permiso, no es un archivo, error desconocido, o ninguna noticia de la lectura) = ilegible
// → { ok: false } y se falla cerrado. Solo "missing" cuenta como nuevo.
function readLockedModes(read, raw) {
  if (read === "missing") return { ok: true, modes: {} }
  if (read !== "ok") return { ok: false, modes: null }
  return parseLockedModes(raw)
}

// ¿Cambiar los ajustes de `before` a `after` ({ id: modo } efectivos) cambiaría el modo de algún
// workspace bloqueado? Mientras locked.json no está guardado, ese cambio se rechaza (0.4.8).
function changesLockedMode(state, before, after) {
  for (var i = 0; i < state.lockedIds.length; i++) {
    var k = String(state.lockedIds[i])
    if ((before || {})[k] !== (after || {})[k]) return true
  }
  return false
}

// Con qué clave se abre `id`: la congelada al bloquearlo o, si no hay, `fallback`.
function authMode(state, id, fallback) {
  var m = (state.authModes || {})[String(id)]
  return m || fallback
}

// Workspaces que lista el panel: 1..base siempre, más los que existen por encima
// y los privados (aunque hoy no existan). Ordenados, sin repetir.
function panelIds(existingIds, privateIds, base) {
  var n = base > 0 ? base : 5
  var ids = []
  for (var i = 1; i <= n; i++) ids.push(i)
  return uniq(ids.concat(existingIds || [], privateIds || []))
}

// Segundos que faltan para que faillock deje volver a intentar, a partir de la
// salida de `faillock --user <u>` (líneas "AAAA-MM-DD HH:MM:SS TIPO ORIGEN V|I").
// 0 si no hay bloqueo. deny/unlockSec son los de /etc/pam.d/omarchy-lock-password.
function faillockWait(text, nowMs, deny, unlockSec) {
  var times = []
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var m = lines[i].match(/^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}):(\d{2})\s+\S+\s+.*\s(V)\s*$/)
    if (!m) continue
    times.push(new Date(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +m[6]).getTime())
  }
  if (times.length < deny) return 0
  times.sort(function(a, b) { return a - b })
  var last = times[times.length - 1]
  var left = Math.ceil((last + unlockSec * 1000 - nowMs) / 1000)
  return left > 0 ? left : 0
}

// Bloquear a mano el workspace actual (atajo o IPC). Si es público es un bloqueo
// puntual: no se toca privateIds, así que al desbloquearlo sigue público.
function lockNow(state, id) {
  var n = Number(id)
  if (!(n > 0)) return state
  return make(state, { lockedIds: uniq(state.lockedIds.concat([n])), pending: pendingWithout(state.pending, [n]) })
}

// Se bloqueó la sesión entera: todo privado vuelve a quedar bloqueado.
function sessionLocked(state) {
  return make(state, { lockedIds: uniq(state.lockedIds.concat(state.privateIds)), pending: {} })
}

// ¿Hay algún privado abierto? Solo entonces vale la pena vigilar el lock de sesión.
function hasUnlockedPrivate(state) {
  for (var i = 0; i < state.privateIds.length; i++)
    if (state.lockedIds.indexOf(state.privateIds[i]) === -1) return true
  return false
}

// Inactividad: qué privados ABIERTOS ya cumplieron su plazo. `targets` = Settings.idleTargets,
// `idleMs` = cuánto lleva el equipo sin teclado ni ratón. Devuelve { lock, wait }: los de
// `wait` solo se bloquean si no suena audio (lo comprueba el servicio).
function idleDue(state, targets, idleMs) {
  var out = { lock: [], wait: [] }
  if (!(idleMs > 0)) return out
  for (var i = 0; i < state.privateIds.length; i++) {
    var id = state.privateIds[i]
    var t = targets[String(id)]
    if (!t || state.lockedIds.indexOf(id) !== -1 || idleMs < t.seconds * 1000) continue
    if (t.audio === "wait") out.wait.push(id)
    else out.lock.push(id)
  }
  return out
}

// Sin actividad, pasar a otro workspace (2026-12-07): estando en `activeWs` y con `idleMs` sin
// teclado ni ratón, el workspace al que hay que ir, o 0. `targets` = Settings.switchTargets.
// Vale esté el privado abierto o ya bloqueado (la tapa también se va de la vista). El servicio
// lo hace una sola vez por rato quieto.
function switchDue(targets, idleMs, activeWs) {
  var t = targets[String(activeWs)]
  if (!t || !(idleMs >= t.seconds * 1000)) return 0
  return t.target
}

// Varios bloqueos a la vez (lockNow de cada uno).
function lockMany(state, ids) {
  var next = state
  for (var i = 0; i < ids.length; i++) next = lockNow(next, ids[i])
  return next
}
