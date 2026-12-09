import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons as Commons
import Quickshell.Io
import Quickshell.Wayland
import "Core.js" as Core
import "Settings.js" as Settings
import "Gate.js" as Gate

// Servicio del plugin: vive mientras el shell corre (keepLoaded). Lleva el estado
// (Core.js), sigue el workspace activo de Hyprland y muestra la capa de bloqueo.
Item {
  id: root

  // Los inyecta el shell si existen.
  property var shell: null
  property var manifest: null

  readonly property string pluginId: "leninzapata.super-workspace-lock"
  // Se actualizan solo en syncFocus()/setLockState(): con bindings, el cambio de
  // workspace reescribía lockState dentro de su propio recálculo (binding loop).
  property int activeWorkspaceId: -1
  property bool activeLocked: false

  // ---------------------------------------------------------------- ajustes
  // ~/.config/omarchy/super-workspace-lock/settings.json (DATOS.md). Carpeta 700 y
  // archivo 600, impuestos al arrancar también a lo que ya existía. Ningún
  // FileView tiene ruta hasta storageReady.
  readonly property string configDir: Quickshell.env("HOME") + "/.config/omarchy/super-workspace-lock"
  property bool storageReady: false
  property bool settingsLoaded: false
  property bool settingsBroken: false
  property var settings: Settings.defaults()

  // Estado de Core.js. Arranca de verdad con la primera lectura de settings.json:
  // todo privado empieza bloqueado.
  property var lockState: Core.start([])
  // Clave de texto del último error de clave (auth.wrong / auth.locked); nunca la clave.
  property string authError: ""

  function applySettingsText(raw) {
    var parsed = null
    try { parsed = JSON.parse(raw && raw.trim().length > 0 ? raw : "{}") } catch (e) { parsed = null }
    // Archivo roto: valores por defecto y el archivo NO se pisa hasta el próximo cambio.
    settingsBroken = parsed === null
    settings = Settings.normalize(parsed)
    var ids = Settings.privateIds(settings)
    if (!settingsLoaded) {
      settingsLoaded = true
      applyShortcut()
      // Los que arrancan bloqueados recuperan el modo de clave congelado de antes (locked.json).
      var saved = readLockedModes()
      var started = Core.restoreAuth(Core.start(ids), saved)
      if (saved === null) {
        lockedReadFailIds = started.lockedIds.slice()
        if (lockedReadFailIds.length > 0) notifyError("error.lockedRead")
      }
      // Al arrancar: ocultar los bloqueados y devolver lo que quedó oculto de antes
      // (un workspace que dejó de ser privado con el shell apagado).
      Quickshell.execDetached(["python3", "-I", visScript, "sync"].concat(started.lockedIds.map(String)))
      lockState = started
      setLockState(Core.focusChanged(started, -1, activeWorkspaceId > 0 ? activeWorkspaceId : -1, Date.now(), {}), "start")
    } else {
      setLockState(Core.syncPrivate(lockState, ids), "settings")
    }
  }

  function savePrivate(id, value) {
    settings = Settings.withPrivate(settings, id, value)
    settingsBroken = false
    settingsFile.setText(JSON.stringify(settings, null, 2) + "\n")
    setLockState(Core.syncPrivate(lockState, Settings.privateIds(settings)), "settings")
  }

  // ------------------------------------------------------------- retardo (B)
  // Privados en modo delay que se dejaron: se bloquean al vencer su plazo.
  Timer {
    id: delayTick
    interval: 1000
    repeat: true
    running: Core.hasPending(root.lockState)
    onTriggered: {
      var next = Core.tick(root.lockState, Date.now())
      if (next !== root.lockState) root.setLockState(next, "delay")
    }
  }

  // ------------------------------------------------------- lock de sesión (H1)
  // Hyprland no avisa cuando se bloquea la sesión. omarchy.lock y LockSigil
  // responden ambos a `omarchy-shell lock isLocked`: se pregunta cada 2 s, y solo
  // mientras haya algún privado abierto (si no, no hay nada que volver a bloquear).
  readonly property bool sessionWatch: settingsLoaded && Core.hasUnlockedPrivate(lockState)

  Timer {
    id: sessionPoll
    interval: 2000
    repeat: true
    running: root.sessionWatch
    onTriggered: if (!sessionProc.running) sessionProc.exec(["omarchy-shell", "lock", "isLocked"])
  }

  Process {
    id: sessionProc
    stdout: StdioCollector {
      onStreamFinished: if (text.trim() === "true") root.setLockState(Core.sessionLocked(root.lockState), "session lock")
    }
  }

  // ------------------------------------------------------------ inactividad (0.4.0)
  // Sin teclado ni ratón durante el plazo de un privado ABIERTO, se bloquea aunque estés
  // dentro. IdleMonitor (ext-idle-notify de Wayland) avisa al primer minuto quieto; desde
  // ahí se cuenta el resto. Ignora los inhibidores (un vídeo no lo frena): el audio se
  // decide aparte, por workspace, con idleAudio "wait". Independiente del bloqueo por
  // inactividad de Omarchy: vale también con «Stay awake» puesto.
  readonly property int idleGraceSec: 60          // = Settings.IDLE_MIN
  readonly property var idleTargets: Settings.idleTargets(settings)
  // switchTargets (2026-12-07): sin actividad, pasar a otro workspace. Se vigila aunque los
  // privados ya estén bloqueados: también se quita la tapa de la vista.
  readonly property var switchTargets: Settings.switchTargets(settings)
  readonly property bool idleWatch: settingsLoaded && ((Core.hasUnlockedPrivate(lockState)
                                    && Object.keys(idleTargets).length > 0) || Object.keys(switchTargets).length > 0)
  property double idleSince: 0                     // ms; 0 = hay actividad

  IdleMonitor {
    id: idleMon
    enabled: root.idleWatch
    timeout: root.idleGraceSec
    respectInhibitors: false
    onIsIdleChanged: {
      root.idleSince = isIdle ? Date.now() - root.idleGraceSec * 1000 : 0
      root.idleSwitched = false
    }
  }

  Timer {
    id: idleTick
    interval: 10000
    repeat: true
    triggeredOnStart: true
    running: root.idleWatch && root.idleSince > 0
    onTriggered: root.checkIdle()
  }

  property var idleWaitIds: []
  property bool idleSwitched: false                // ya se cambió en este rato quieto
  function checkIdle() {
    if (!(idleSince > 0)) return
    // Primero el cambio de workspace: al salir del privado, este se bloquea por su regla.
    if (!idleSwitched) {
      var ws = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : -1
      var target = Core.switchDue(switchTargets, Date.now() - idleSince, ws)
      if (target > 0) {
        idleSwitched = true
        log("idle " + Math.round((Date.now() - idleSince) / 1000) + "s on ws " + ws + ": switch to ws " + target)
        Quickshell.execDetached(["hyprctl", "dispatch", 'hl.dsp.focus({ workspace = "' + target + '" })'])
      }
    }
    var due = Core.idleDue(lockState, idleTargets, Date.now() - idleSince)
    if (due.lock.length > 0) setLockState(Core.lockMany(lockState, due.lock), "idle " + Math.round((Date.now() - idleSince) / 1000) + "s")
    if (due.wait.length > 0 && !audioProc.running) {
      idleWaitIds = due.wait
      audioProc.exec(["pactl", "list", "sinks", "short"])
    }
  }

  // ¿Suena algo? Una salida en RUNNING = hay audio en curso. Si pactl falla, no se sabe:
  // se bloquea (la privacidad manda sobre la comodidad).
  Process {
    id: audioProc
    stdout: StdioCollector {
      onStreamFinished: {
        var playing = /\tRUNNING\s*$/m.test(text)
        if (!playing && root.idleSince > 0) root.setLockState(Core.lockMany(root.lockState, root.idleWaitIds), "idle, no audio")
        root.idleWaitIds = []
      }
    }
  }

  // ------------------------------------------------------------ atajo global
  // lockShortcut se registra en caliente (hyprctl eval): al arrancar, al cambiar el
  // ajuste y tras cada recarga de Hyprland. Antes se leen los atajos de Hyprland: una
  // tecla que ya usa otra cosa no se pisa (queda en shortcutConflict y se avisa en los
  // ajustes), y de los anteriores solo se suelta lo que es nuestro.
  property var appliedShortcuts: []
  property string shortcutConflict: ""

  function applyShortcut() { bindsProc.exec(["hyprctl", "binds", "-j"]) }

  Process {
    id: bindsProc
    stdout: StdioCollector {
      onStreamFinished: {
        var s = Gate.shortcutLua(root.settings.lockShortcut, root.appliedShortcuts, Gate.bindOwners(text))
        root.appliedShortcuts = s.applied
        root.shortcutConflict = s.conflict
        if (s.lua.length > 0) Quickshell.execDetached(["hyprctl", "eval", s.lua])
        if (s.retry) shortcutRetry.restart()
      }
    }
  }
  // No se pudo leer la lista de atajos: no se tocó nada; se reintenta.
  Timer { id: shortcutRetry; interval: 3000; onTriggered: if (root.settingsLoaded) root.applyShortcut() }

  onSettingsChanged: if (settingsLoaded && Gate.normChord(settings.lockShortcut) !== (appliedShortcuts[0] || null)) applyShortcut()

  // Bloquear ya un workspace concreto (botón del panel). Si es el activo, sale la capa.
  function lockWorkspace(id) {
    if (id > 0) setLockState(Core.lockNow(lockState, id), "panel")
  }

  // Bloquear ya el workspace activo (atajo / IPC). En uno público: bloqueo puntual.
  function lockCurrent() {
    if (activeWorkspaceId > 0) setLockState(Core.lockNow(lockState, activeWorkspaceId), "shortcut")
  }

  // ------------------------------------------------------------ ventana de ajustes (B)
  property bool settingsOpen: false
  function openSettings() { settingsOpen = true; settingsFocusTimer.restart() }
  Timer { id: settingsFocusTimer; interval: 250; onTriggered: Quickshell.execDetached(["hyprctl", "eval", Gate.focusSettingsLua()]) }
  function closeSettings() { settingsOpen = false }

  // Guarda unos ajustes completos (la ventana de ajustes). Normaliza, escribe y
  // aplica: privados, atajo (onSettingsChanged) y retardos en el próximo cambio.
  // El modo de clave propio de un workspace bloqueado no se cambia (la ventana ya lo impide);
  // lo que cambie por Default lo hereda solo desde el próximo bloqueo (Core.freezeAuth).
  function saveSettings(next) {
    if (!settingsLoaded) return "error: settings not loaded"
    var clean = Settings.normalize(next)
    for (var i = 0; i < lockState.lockedIds.length; i++) {
      var k = String(lockState.lockedIds[i])
      var was = (settings.workspaces[k] || {}).passwordMode, now = (clean.workspaces[k] || {}).passwordMode
      if (was !== now) return "error: locked"
    }
    // locked.json sin guardar: nada que cambie el modo de un bloqueado (tampoco por Default).
    if (authStateUnsaved && Core.changesLockedMode(lockState, passwordModes(lockState.lockedIds),
                                                   passwordModesOf(clean, lockState.lockedIds)))
      return "error: lock state not saved"
    settings = clean
    settingsBroken = false
    settingsFile.setText(JSON.stringify(settings, null, 2) + "\n")
    setLockState(Core.syncPrivate(lockState, Settings.privateIds(settings)), "settings")
    return "ok"
  }

  // Clave propia (B5). La clave va a hash.py por stdin y se borra en cuanto se
  // escribe; de passwords.json el servicio solo mira QUÉ workspaces tienen entrada.
  property var ownPasswordIds: []
  property string ownStatus: ""      // "", "busy", "saved", "removed", "error", "locked"

  // Con el workspace bloqueado no se toca su clave (Core.canSetOwnPassword): la ventana
  // ya lo impide, y aquí se vuelve a mirar por si llega de otro lado o se bloqueó entre medias.
  function setOwnPassword(id, password) {
    if (ownProc.running || !password) return
    if (!Core.canSetOwnPassword(lockState, id)) { ownStatus = "locked"; return }
    ownStatus = "busy"
    ownProc.secret = password
    ownProc.mode = "set"
    ownProc.exec(["python3", "-I", String(Qt.resolvedUrl("hash.py")).replace(/^file:\/\//, ""), "set", String(id)])
  }

  function removeOwnPassword(id) {
    if (ownProc.running) return
    if (!Core.canSetOwnPassword(lockState, id)) { ownStatus = "locked"; return }
    ownStatus = "busy"
    ownProc.secret = ""
    ownProc.mode = "remove"
    ownProc.exec(["python3", "-I", String(Qt.resolvedUrl("hash.py")).replace(/^file:\/\//, ""), "remove", String(id)])
  }

  Process {
    id: ownProc
    property string secret: ""
    property string mode: ""
    stdinEnabled: true
    onStarted: {
      if (secret.length > 0) write(secret + "\n")
      secret = ""
    }
    onExited: function(exitCode) {
      root.ownStatus = exitCode === 0 ? (mode === "set" ? "saved" : "removed") : "error"
      passwordsFile.reload()
    }
  }

  FileView {
    id: passwordsFile
    path: root.storageReady ? root.configDir + "/passwords.json" : ""
    watchChanges: true
    printErrors: false
    onLoaded: {
      var ids = []
      try {
        var d = JSON.parse(text())
        for (var k in (d.entries || {})) if (parseInt(k, 10) > 0) ids.push(parseInt(k, 10))
      } catch (e) {}
      root.ownPasswordIds = ids
    }
    onLoadFailed: root.ownPasswordIds = []
    onFileChanged: reload()
  }

  SettingsWindow {
    service: root
    strings: strings
    visible: root.settingsOpen
    onVisibleChanged: if (!visible) root.settingsOpen = false
  }

  // Lo llama el panel de la barra (BarWidget.qml). Devuelve "ok" o "error: …".
  function requestPrivate(id, on) {
    if (!settingsLoaded) return "error: settings not loaded"
    if (!Core.canSetPrivate(lockState, id, on)) return "error: locked"
    savePrivate(id, on)
    return "ok"
  }

  Process {
    id: initProc
    command: ["sh", "-c", 'umask 077\n'
              + 'mkdir -p "$1"\n'
              + 'chmod 700 "$1"\n'
              + '[ -e "$1/settings.json" ] || [ -L "$1/settings.json" ] || : > "$1/settings.json"\n'
              + '[ -e "$1/locked.json" ] || [ -L "$1/locked.json" ] || : > "$1/locked.json"\n'
              + 'find "$1" -maxdepth 1 -type f ! -perm 600 -exec chmod 600 {} +',
              "init", root.configDir]
    onExited: root.storageReady = true
  }

  // Modo de clave congelado de cada workspace bloqueado (Core.freezeAuth), para que una recarga
  // del plugin o del shell no lo cambie: { "3": "own" }. Se lee de golpe (blockLoading) al
  // arrancar, antes del primer setLockState, y se reescribe cuando cambia.
  // 0.4.8 (reparo de HANCORE-linux a la 0.4.7): solo cuenta como guardado cuando llega `saved`.
  // Si la escritura falla se reintenta, se avisa, y mientras tanto los ajustes no pueden cambiar
  // el modo de un workspace bloqueado (Core.changesLockedMode): así, aunque se recargue con el
  // archivo viejo, los ajustes siguen dando el mismo modo que tenía al bloquearse.
  FileView {
    id: lockedFile
    path: root.storageReady ? root.configDir + "/locked.json" : ""
    blockLoading: true
    blockWrites: true
    atomicWrites: true
    printErrors: false
    onSaved: {
      // La escritura atómica crea el archivo con la umask del shell: se deja en 600 como el resto.
      Quickshell.execDetached(["chmod", "600", root.configDir + "/locked.json"])
      root.lockedSavedText = root.lockedWritingText
      if (root.lockedSaveError) root.log("locked.json saved again")
      root.lockedSaveError = false
    }
    onSaveFailed: function(error) {
      if (!root.lockedSaveError) {
        root.log("locked.json: save failed (" + error + "), retrying")
        root.notifyError("error.lockedSave")
      }
      root.lockedSaveError = true
    }
    // Reintento: FileView no reescribe un texto igual al que ya tiene en memoria (aunque la
    // escritura anterior fallara), así que primero se relee del disco y luego se escribe. Si el
    // disco ya tiene lo pendiente, eso cuenta como guardado.
    // `lockedLoad` guarda cómo fue la última lectura (0.4.9): la de arranque la usa
    // readLockedModes() para separar "no existe" de "no se pudo leer". Ojo: `loaded` de FileView
    // vale true también cuando la lectura falla (sin permiso, es una carpeta), por eso la señal.
    onLoaded: { root.lockedLoad = "ok"; root.afterLockedReload(true) }
    onLoadFailed: function(error) {
      root.lockedLoad = error === FileViewError.FileNotFound ? "missing" : "failed:" + FileViewError.toString(error)
      root.afterLockedReload(false)
    }
  }
  property string lockedLoad: ""   // "" = sin noticia de la lectura (cuenta como ilegible)
  property bool lockedRetrying: false

  function afterLockedReload(found) {
    if (!lockedRetrying) return
    lockedRetrying = false
    if (found && String(lockedFile.text()).trim() === lockedPendingText) {
      lockedSavedText = lockedPendingText
      if (lockedSaveError) log("locked.json saved again")
      lockedSaveError = false
      return
    }
    writeLockedModes()
  }
  property string lockedPendingText: ""   // lo que debe haber en disco
  property string lockedWritingText: ""   // lo que se está escribiendo
  property string lockedSavedText: ""     // lo que el disco confirmó
  property bool lockedSaveError: false
  // locked.json no se pudo leer al arrancar: estos workspaces abren solo con la clave del
  // sistema (Core.restoreAuth con null) y el aviso sigue mientras alguno siga bloqueado.
  property var lockedReadFailIds: []
  readonly property bool authStateUnsaved: lockedSaveError || lockedPendingText !== lockedSavedText
  readonly property string authStateError: lockedSaveError ? "error.lockedSave"
                                         : (lockedReadFailIds.length > 0 ? "error.lockedRead" : "")

  Timer {
    id: lockedRetry
    interval: 5000
    repeat: true
    running: root.settingsLoaded && root.authStateUnsaved
    onTriggered: { root.lockedRetrying = true; lockedFile.reload() }
  }

  // Al arrancar: el modo guardado de cada uno, o null si no se pudo leer. Con blockLoading la
  // señal de la lectura (onLoaded/onLoadFailed) llega antes de que text() vuelva. Solo un archivo
  // que NO EXISTE cuenta como primera vez; cualquier otro fallo de lectura falla cerrado.
  function readLockedModes() {
    var raw = ""
    try { raw = String(lockedFile.text()) } catch (e) { raw = ""; lockedLoad = "failed:" + e }
    var parsed = Core.readLockedModes(lockedLoad, raw)
    lockedSavedText = parsed.ok ? raw.trim() : ""
    lockedPendingText = lockedSavedText
    if (!parsed.ok) {
      log("locked.json unreadable (" + (lockedLoad === "ok" ? "invalid content" : (lockedLoad || "no read result"))
          + "): locked workspaces open with the system password only")
      return null
    }
    return parsed.modes
  }

  function saveLockedModes() {
    if (!settingsLoaded || !storageReady) return
    var text = JSON.stringify(lockState.authModes || {})
    if (text === lockedPendingText && !lockedSaveError) return
    lockedPendingText = text
    writeLockedModes()
  }

  function writeLockedModes() {
    if (!storageReady || lockedPendingText === "") return
    lockedWritingText = lockedPendingText
    lockedFile.setText(lockedPendingText + "\n")
  }

  // Aviso visible (notificación crítica de Omarchy) con el texto traducido de `key`; si las
  // traducciones aún no cargaron (arranque), en inglés.
  function notifyError(key) {
    var en = { "error.lockedSave": "Couldn't save the lock state (locked.json). Password type changes for locked workspaces are blocked until it saves.",
               "error.lockedRead": "locked.json couldn't be read: locked workspaces open with the system password only until they are unlocked." }
    var msg = translations ? translations.t(key) : key
    if (!msg || msg === key) msg = en[key] || key
    Quickshell.execDetached(["notify-send", "-u", "critical", "-a", "Super Workspace Lock", "Super Workspace Lock", msg])
  }

  FileView {
    id: settingsFile
    path: root.storageReady ? root.configDir + "/settings.json" : ""
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.applySettingsText(text())
    onLoadFailed: if (root.storageReady) root.applySettingsText("{}")
    onFileChanged: reload()
  }

  // `why` = qué lo disparó, para el registro (journalctl -t super-workspace-lock).
  function setLockState(next, why) {
    var before = lockState ? lockState.lockedIds : []
    next = Core.freezeAuth(lockState, next, passwordModes(next.lockedIds))
    lockState = next
    saveLockedModes()
    if (lockedReadFailIds.length > 0)
      lockedReadFailIds = lockedReadFailIds.filter(function(id) { return next.lockedIds.indexOf(id) !== -1 })
    activeLocked = Core.isLocked(next, activeWorkspaceId)
    var locked = next.lockedIds.filter(function(id) { return before.indexOf(id) === -1 })
    var opened = before.filter(function(id) { return next.lockedIds.indexOf(id) === -1 })
    if (locked.length > 0) log("lock ws " + locked.join(",") + " (" + (why || "?") + ") · active ws " + activeWorkspaceId)
    if (opened.length > 0) log("unlock ws " + opened.join(",") + " (" + (why || "?") + ") · active ws " + activeWorkspaceId)
    syncVisibility(before, next.lockedIds)
    syncCovers()
  }

  // Modo de clave de los ajustes de ahora para esos workspaces ({ id: "own"|"system" }).
  function passwordModes(ids) { return passwordModesOf(settings, ids) }
  function passwordModesOf(conf, ids) {
    var out = {}
    for (var i = 0; i < ids.length; i++) out[String(ids[i])] = Settings.effective(conf, ids[i]).passwordMode
    return out
  }

  // Con qué clave se abre `id`: la que tenía al bloquearse, aunque luego cambien los ajustes.
  function usesOwnPassword(id) {
    return Core.authMode(lockState, id, Settings.effective(settings, id).passwordMode) === "own"
  }

  // Registro (2026-12-07): qué se bloqueó, cuándo y por qué, y cada entrada/salida del
  // submap. Va al journal: `journalctl --user -t super-workspace-lock`. Sin claves ni títulos.
  function log(msg) { Quickshell.execDetached(["logger", "-t", "super-workspace-lock", msg]) }

  // ------------------------------------------------------- ventanas invisibles
  // Las ventanas de un workspace bloqueado van a opacidad 0 (vis.py guarda y devuelve
  // la original). Hyprland anima el cambio de workspace antes de que el plugin se
  // entere: sin esto, esa transición enseñaba un instante lo que había detrás.
  readonly property string visScript: String(Qt.resolvedUrl("vis.py")).replace(/^file:\/\//, "")

  function vis(cmd, ids) {
    if (ids.length === 0) return
    Quickshell.execDetached(["python3", "-I", visScript, cmd].concat(ids.map(String)))
  }

  function syncVisibility(before, after) {
    vis("hide", after.filter(function(id) { return before.indexOf(id) === -1 }))
    vis("show", before.filter(function(id) { return after.indexOf(id) === -1 }))
  }

  // ------------------------------------------------------------ tapas (0.3.3)
  // Una ventana tapa por workspace bloqueado (CoverWindow.qml). Primero se registra su
  // regla (que nazca en su workspace, «silent»); solo entonces entra en coverIds y se crea.
  property var coverIds: []
  property var coverReadyIds: []
  readonly property bool activeCoverReady: coverReadyIds.indexOf(activeWorkspaceId) !== -1

  function syncCovers() {
    var want = lockState.lockedIds
    var keep = coverIds.filter(function(id) { return want.indexOf(id) !== -1 })
    coverReadyIds = coverReadyIds.filter(function(id) { return want.indexOf(id) !== -1 })
    var add = want.filter(function(id) { return coverIds.indexOf(id) === -1 })
    coverIds = keep
    if (add.length === 0) return
    coverRuleProc.pending = add
    coverRuleProc.exec(["hyprctl", "eval", add.map(Gate.coverRuleLua).join("; ")])
  }

  Process {
    id: coverRuleProc
    property var pending: []
    onExited: {
      var next = root.coverIds.slice()
      for (var i = 0; i < pending.length; i++)
        if (root.lockState.lockedIds.indexOf(pending[i]) !== -1 && next.indexOf(pending[i]) === -1) next.push(pending[i])
      root.coverIds = next
      coverFsTimer.restart()
    }
  }

  // Ya mapeadas: a pantalla completa (por dirección; no cambia el workspace activo).
  Timer {
    id: coverFsTimer
    interval: 350
    onTriggered: {
      var ids = root.coverIds.slice()
      Quickshell.execDetached(["hyprctl", "eval", ids.map(Gate.coverFullscreenLua).join("; ")])
      coverReadyTimer.pending = ids
      coverReadyTimer.restart()
    }
  }
  Timer {
    id: coverReadyTimer
    property var pending: []
    interval: 250
    onTriggered: root.coverReadyIds = pending.filter(function(id) { return root.coverIds.indexOf(id) !== -1 })
  }

  Variants {
    model: root.coverIds
    delegate: CoverWindow {
      required property var modelData
      workspaceId: modelData
      strings: root.translations
      useOwnPassword: root.usesOwnPassword(modelData)
      visible: true
    }
  }

  // Una ventana que se abre o llega a un workspace bloqueado también se oculta.
  Timer {
    id: rehideTimer
    interval: 150
    onTriggered: root.vis("hide", root.lockState.lockedIds)
  }

  // El workspace activo cambió: el que se deja, si es privado, se bloquea.
  function syncFocus() {
    var id = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : -1
    if (id <= 0 || id === activeWorkspaceId) return
    var next = Core.focusChanged(lockState, activeWorkspaceId, id, Date.now(), Settings.delays(settings))
    var left = activeWorkspaceId
    activeWorkspaceId = id
    setLockState(next, "left ws " + left + " for ws " + id)
  }

  Connections {
    target: Hyprland
    function onFocusedWorkspaceChanged() { root.syncFocus() }
  }

  // ---------------------------------------------------------------- Hyprland
  // Mientras se ve la capa: blur fuerte + submap con solo los atajos permitidos
  // (Gate.js). Antes de entrar hacen falta el caché de atajos de Omarchy y el blur
  // que tenía Lenin, para devolverlo igual al salir.
  property var records: ({})
  property var prevBlur: null
  property bool recordsReady: false
  property bool gateOn: false        // submap + blur pedidos a Hyprland
  property bool blurActive: false    // Hyprland confirmó: la capa ya puede ser translúcida
  property var missingAllowed: []
  readonly property bool hyprReady: recordsReady && prevBlur !== null

  onActiveLockedChanged: applyGate()
  onHyprReadyChanged: applyGate()

  function applyGate() {
    if (activeLocked && hyprReady && !gateOn) {
      var g = Gate.enterLua(settings.lockedAllowedShortcuts, records)
      missingAllowed = g.missing
      gateOn = true
      log("submap enter · ws " + activeWorkspaceId)
      gateSend("enter", g.lua)
      var wd = Gate.watchdogCmd(shellPid)
      if (wd) Quickshell.execDetached(wd)
    } else if (!activeLocked && gateOn) {
      gateOn = false
      blurActive = false
      log("submap exit · ws " + activeWorkspaceId)
      gateSend("exit", Gate.exitLua(prevBlur))
    }
  }

  // Entrar y salir del submap van EN ORDEN, uno tras otro. Antes la entrada iba por
  // gateProc y la salida suelta (execDetached): si el bloqueo y el cambio de workspace
  // por inactividad caían en el mismo tic, la salida podía llegar a Hyprland antes que
  // la entrada y el submap quedaba puesto sin capa (2026-12-07, teclado «trabado»).
  property var gateQueue: []
  property string gateRunning: ""
  function gateSend(kind, lua) {
    gateQueue = gateQueue.concat([{ kind: kind, lua: lua }])
    gatePump()
  }
  function gatePump() {
    if (gateProc.running || gateQueue.length === 0) return
    var next = gateQueue[0]
    gateQueue = gateQueue.slice(1)
    gateRunning = next.kind
    gateProc.exec(["hyprctl", "eval", next.lua])
  }

  // Red de seguridad: Hyprland avisa de cada cambio de submap. Si queda en el nuestro sin
  // que el plugin lo haya pedido (ni capa), se sale. Cubre lo que el vigía no: el shell
  // sigue vivo pero el estado de Hyprland y el del plugin no coinciden.
  function checkSubmap(name) {
    if (name === Gate.SUBMAP && !gateOn && gateQueue.length === 0 && gateRunning === "") {
      log("submap " + Gate.SUBMAP + " without lock layer: leaving it")
      gateSend("exit", Gate.exitLua(prevBlur))
    }
  }

  // PID del proceso del shell (el padre de un sh lanzado con Process), para el vigía.
  property int shellPid: 0
  Process {
    id: pidProc
    command: ["sh", "-c", "echo $PPID; hyprctl submap"]
    stdout: StdioCollector {
      onStreamFinished: {
        var lines = text.trim().split("\n")
        root.shellPid = parseInt(lines[0], 10) || 0
        // Un shell anterior murió con la capa puesta: devolver la config de Lenin.
        if ((lines[1] || "").trim() === Gate.SUBMAP) Quickshell.execDetached(Gate.recoverCmd())
      }
    }
  }

  function refreshHyprland() {
    blurActive = false
    // Una recarga NO saca del submap: si estaba puesto, se sale; applyGate vuelve a entrar
    // en cuanto haya caché y blur, si sigue bloqueado.
    if (gateOn) { log("hyprland reload: submap reset"); gateSend("exit", 'hl.dispatch(hl.dsp.submap("reset"))') }
    gateOn = false
    recordsReady = false
    prevBlur = null
    Quickshell.execDetached(["hyprctl", "eval", Gate.layerRuleLua()])
    if (settingsLoaded) { appliedShortcuts = []; applyShortcut() }
    recordsProc.exec(["sh", "-c", "omarchy-menu-keybindings --print >/dev/null 2>&1; "
      + "f=$(ls -t \"$HOME\"/.cache/omarchy/keybindings-*.records 2>/dev/null | head -1); "
      + "[ -n \"$f\" ] && cat \"$f\""])
    blurProc.exec(["sh", "-c", "for o in enabled size passes; do hyprctl getoption decoration:blur:$o -j; done"])
    animProc.exec(["hyprctl", "animations", "-j"])
  }

  Process {
    id: recordsProc
    stdout: StdioCollector {
      onStreamFinished: { root.records = Gate.parseRecords(text); root.recordsReady = true }
    }
  }

  property int workspaceAnimMs: 300
  Process {
    id: animProc
    stdout: StdioCollector { onStreamFinished: root.workspaceAnimMs = Gate.workspaceAnimMs(text) }
  }

  Process {
    id: blurProc
    stdout: StdioCollector {
      onStreamFinished: root.prevBlur = Gate.parseBlurOptions(text)
    }
  }

  // Cuando la entrada terminó, el blur ya está activo: la capa puede aclararse.
  Process {
    id: gateProc
    onExited: {
      if (root.gateRunning === "enter" && root.gateOn) root.blurActive = true
      root.gateRunning = ""
      root.gatePump()
      // Se comprueba al final de cada tanda: lo que dice Hyprland contra lo pedido.
      if (root.gateQueue.length === 0 && !root.gateOn) submapCheckTimer.restart()
    }
  }
  Timer { id: submapCheckTimer; interval: 400; onTriggered: if (!submapProc.running) submapProc.exec(["hyprctl", "submap"]) }
  Process {
    id: submapProc
    stdout: StdioCollector { onStreamFinished: root.checkSubmap(text.trim()) }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      // Una recarga de Hyprland borra reglas, submap y blur pedidos en caliente.
      if (event && event.name === "configreloaded") reloadTimer.restart()
      if (event && event.name === "submap") root.checkSubmap(String(event.data || "").trim())
      if (event && (event.name === "openwindow" || event.name === "movewindowv2")
          && root.lockState.lockedIds.length > 0) rehideTimer.restart()
    }
  }
  Timer { id: reloadTimer; interval: 300; onTriggered: root.refreshHyprland() }

  Component.onDestruction: {
    if (gateOn) Quickshell.execDetached(["hyprctl", "eval", Gate.exitLua(prevBlur)])
    var off = Gate.releaseCmd(String(Qt.resolvedUrl("binds.py")).replace(/^file:\/\//, ""), appliedShortcuts)
    if (off) Quickshell.execDetached(off)
  }

  Component.onCompleted: {
    syncFocus()
    pidProc.running = true
    refreshHyprland()
    initProc.running = true
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }
  // Con nombre propio: dentro de un delegado, `strings: strings` se apunta a sí mismo.
  readonly property var translations: strings

  LockLayer {
    shown: root.activeLocked
    workspaceId: root.activeWorkspaceId
    strings: strings
    blurActive: root.blurActive
    useOwnPassword: root.usesOwnPassword(root.activeWorkspaceId)
    coverReady: root.activeCoverReady
    revealDelay: root.workspaceAnimMs + 60
    onUnlocked: function(id) { root.authError = ""; root.setLockState(Core.unlockOk(root.lockState, id), "password") }
    onErrorReported: function(key) { root.authError = key }
  }

  // IPC: omarchy-shell leninzapata.super-workspace-lock <fn> [args]
  // Es también la puerta de las autopruebas (PLAN.md §1 Accesos).
  Commons.ShellIpc {
    target: root.pluginId

    function state(): string {
      return JSON.stringify({
        version: root.manifest && root.manifest.version ? root.manifest.version : "",
        activeWorkspaceId: root.activeWorkspaceId,
        private: root.lockState.privateIds,
        settingsLoaded: root.settingsLoaded,
        settingsBroken: root.settingsBroken,
        locked: root.lockState.lockedIds,
        pending: root.lockState.pending,
        authModes: root.lockState.authModes || {},
        authStateUnsaved: root.authStateUnsaved,
        authStateError: root.authStateError,
        gateOn: root.gateOn,
        gateQueue: root.gateQueue.length,
        blurActive: root.blurActive,
        allowedMissing: root.missingAllowed,
        authError: root.authError,
        shortcut: root.appliedShortcuts,
        shortcutConflict: root.shortcutConflict,
        shellPid: root.shellPid,
        sessionWatch: root.sessionWatch,
        idleWatch: root.idleWatch,
        idleSince: root.idleSince,
        idleTargets: root.idleTargets,
        switchTargets: root.switchTargets,
        idleSwitched: root.idleSwitched,
        settingsOpen: root.settingsOpen,
        language: Commons.I18n.language,
        name: strings.t("plugin.name")
      })
    }

    function openSettings(): string { root.openSettings(); return "ok" }
    function closeSettings(): string { root.closeSettings(); return "ok" }

    function lockCurrent(): string {
      root.lockCurrent()
      return "ok"
    }

    function setPrivate(id: string, value: string): string {
      var n = parseInt(id, 10)
      if (!(n > 0)) return "error: id"
      return root.requestPrivate(n, value === "true")
    }
  }
}
