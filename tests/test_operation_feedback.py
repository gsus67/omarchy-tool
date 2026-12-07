"""Execute the panel's actual JS functions through delayed/failing operations."""
from pathlib import Path
import re
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]


class ModuleControls(unittest.TestCase):
    def test_install_buttons_are_used_only_for_installable_modules(self):
        panel = (ROOT / "ToolPanel.qml").read_text()
        installable = set(re.findall(r'\{ id: "([^"]+)"[^\n]*installable: true', panel))
        self.assertEqual(installable, {
            "windows-disks", "usb-windows", "web-devices", "disk-tiles",
            "exe-icons", "exe-proton", "network-ip",
        })
        self.assertIn("visible: entry.switchable && !entry.installable", panel)
        self.assertIn('parent.on ? "disable" : "enable"', panel)
        self.assertIn('parent.on ? "Desinstalar" : "Instalar"', panel)
        for label in ("Instalando…", "Aplicando…"):
            self.assertIn(label, panel)

    def test_disks_and_browser_devices_use_add_remove_buttons(self):
        for filename, module in (("WindowsDisks.qml", "windows-disks"), ("WebDevices.qml", "web-devices")):
            with self.subTest(module=module):
                page = (ROOT / "modules" / filename).read_text()
                self.assertIn("ActionRow {", page)
                self.assertNotIn("Toggle {", page)
                if module == "web-devices":
                    self.assertIn('"web-devices", modelData.selected ? "remove" : "add"', page)
                else:
                    for action in ("add", "remove"):
                        self.assertIn(f'"{module}", "{action}"', page)

    def test_plugins_and_usb_devices_keep_their_switches(self):
        for filename, action in (("Plugins.qml", "plugins"), ("UsbWindows.qml", "usb-windows")):
            with self.subTest(page=filename):
                page = (ROOT / "modules" / filename).read_text()
                self.assertIn("Toggle {", page)
                self.assertIn(f'"{action}"', page)


def function(source, name):
    match = re.search(r"function " + name + r"\([^)]*\)\s*\{", source)
    start, depth = match.start(), 1
    position = match.end()
    while depth:
        char = source[position]
        depth += (char == "{") - (char == "}")
        position += 1
    # QML methods resolve unqualified properties against their owning object.
    return "root." + name + " = (function() { with(root) { return " + source[start:position] + "; } })();"


def progress_library():
    """Ui/progress.js as a Node `Progress` object, like QML's `as Progress` import."""
    source = (ROOT / "Ui" / "progress.js").read_text().replace(".pragma library", "", 1)
    names = re.findall(r"^function (\w+)\(", source, re.MULTILINE)
    return ("const Progress = (function() {\n" + source + "\nreturn {" + ", ".join(names) + "};\n})();\n")


@unittest.skipUnless(shutil.which("node"), "Node is required to execute QML JavaScript (installed in CI)")
class OperationFeedback(unittest.TestCase):
    def test_windows_vm_explains_when_rdp_is_unavailable(self):
        page = (ROOT / "modules" / "WindowsVm.qml").read_text()
        self.assertIn("readonly property string rdpBlockReason: rdpUnavailableReason()", page)
        self.assertIn('visible: text !== ""\n      text: root.rdpBlockReason', page)
        self.assertIn('enabled: root.rdpBlockReason === ""', page)
        program = """
const assert = require('node:assert/strict');
const root = {t: s => s, status: {}, tool: {rdpRunning: false}, busy: false};
const user = {text: '   '};
const credential = {text: ''};
""" + function(page, "rdpUnavailableReason") + """
root.status = {rdpClient: false, running: true, rdpReady: true};
assert.match(root.rdpUnavailableReason(), /FreeRDP/);
root.status = {rdpClient: true, running: false, rdpReady: false};
assert.match(root.rdpUnavailableReason(), /Inicia Windows/);
root.status.running = true;
assert.match(root.rdpUnavailableReason(), /iniciando.*Escritorio remoto/);
root.status.rdpReady = true;
assert.match(root.rdpUnavailableReason(), /Escribe el usuario/);
user.text = 'WindowsUser';
assert.match(root.rdpUnavailableReason(), /Sin llavero disponible/);
credential.text = 'password';
assert.equal(root.rdpUnavailableReason(), '');
credential.text = '';
root.status.keyring = true;
assert.equal(root.rdpUnavailableReason(), '');
root.tool.rdpRunning = true;
assert.match(root.rdpUnavailableReason(), /sesión de Escritorio remoto abierta/);
root.tool.rdpRunning = false;
root.busy = true;
assert.match(root.rdpUnavailableReason(), /operación en curso/);
root.busy = false;
root.tool = null;
assert.match(root.rdpUnavailableReason(), /no está disponible/);
"""
        result = subprocess.run(  # noqa: S603
            [shutil.which("node"), "-e", program], capture_output=True, text=True, timeout=10
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_windows_vm_install_requires_space_for_disk_and_download(self):
        page = (ROOT / "modules" / "WindowsVm.qml").read_text()
        space = re.search(r"readonly property int spaceNeeded: ([^\n]+)", page).group(1)
        install = re.search(r'enabled: ([^\n]+)\n\s*onClicked: root.run\(\["install"', page).group(1)
        program = f"""
const assert = require('node:assert/strict');
const disk = {{text: '64'}};
const status = {{kvm: true, retained: false, freeGiB: 73}};
const root = {{status, busy: false, valid: true, get spaceNeeded() {{ return {space}; }}}};
const enabled = () => {install};
assert.equal(root.spaceNeeded, 74);
assert.equal(enabled(), false);
status.freeGiB = 74;
assert.equal(enabled(), true);
disk.text = '128';
assert.equal(root.spaceNeeded, 138);
assert.equal(enabled(), false);
status.retained = true;
status.freeGiB = 9;
assert.equal(root.spaceNeeded, 10);
assert.equal(enabled(), false);
status.freeGiB = 10;
assert.equal(enabled(), true);
"""
        result = subprocess.run(  # noqa: S603
            [shutil.which("node"), "-e", program], capture_output=True, text=True, timeout=10
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_actual_panel_functions_wait_for_status_and_never_claim_false_success(self):
        source = (ROOT / "ToolPanel.qml").read_text()
        program = r'''
const assert = require('node:assert/strict');
const tasks = [];
const Qt = {callLater: callback => tasks.push(callback)};
const root = {t:s=>s, toolPath:'/fake/tool', modules:[{id:'disk-tiles',title:'Discos en mosaicos'}],
  status:{modules:{}}, queue:[], pendingFeedback:null, activeAction:[], feedback:'', error:'', busy:false,
  progress:null, progressNow:0};
const actionProc = {running:false,command:[]};
const statusProc = {running:false};
''' + progress_library()
        for name in ("moduleStatus", "actionTitle", "isSwitch", "diskTilesMessage", "completeFeedback", "refresh", "pump"):
            program += function(source, name) + "\n"
        program += r'''
root.queue.push(['disk-tiles','enable']);
root.pump();
assert.equal(root.busy,true);
assert.match(root.feedback,/Preparando y activando/);
assert.deepEqual(actionProc.command,['/fake/tool','disk-tiles','enable']);
assert.equal(root.progress.step,'Discos en mosaicos','the strip does not repeat the feedback line');
assert.equal(root.progress.percent,-1,'no percent until the action prints one');
assert.equal(root.progress.startedAt,root.progressNow);
actionProc.running=false;
root.pendingFeedback={args:['disk-tiles','enable'],exitCode:0};
root.queue.push(['disk-tiles','disable']);
root.pump();
assert.equal(root.queue.length,1,'next mutation waits for the completion status');
root.status.modules['disk-tiles']={enabled:true,applied:true,restartRequired:true,ready:false};
root.completeFeedback(true);
assert.equal(root.busy,false);
assert.match(root.feedback,/Cierra Archivos/);
assert.doesNotMatch(root.feedback,/Vista lista/);
assert.equal(root.pendingFeedback,null);

root.status.modules['disk-tiles'].ready=true;
assert.match(root.diskTilesMessage(),/Vista lista/);
root.status.modules['disk-tiles']={enabled:true,applied:true,restartRequired:false,ready:false};
assert.match(root.diskTilesMessage(),/Abre Archivos/);

for (const [exitCode,readable,applied] of [[7,true,true],[0,false,true],[0,true,false]]) {
  root.busy=true; root.error='';
  root.status.modules['disk-tiles']={enabled:true,applied};
  root.pendingFeedback={args:['disk-tiles','enable'],exitCode};
  root.completeFeedback(readable);
  assert.match(root.feedback,/No se pudo completar/);
  assert.notEqual(root.error,'');
  assert.equal(root.busy,false);
}

root.error='';
root.status.modules['disk-tiles']={enabled:false,applied:true};
root.pendingFeedback={args:['disk-tiles','disable'],exitCode:0};
root.completeFeedback(true);
assert.match(root.feedback,/Limpieza terminada/);
assert.equal(root.isSwitch(['apply']),false,'background sync is not a manual switch');
statusProc.running=true;
root.refreshPending=false;
root.refresh();
assert.equal(root.refreshPending,true,'an in-flight status must be refreshed again after the operation');
'''
        # Run repository QML code in Node without invoking a shell.
        result = subprocess.run(  # noqa: S603
            [shutil.which("node"), "-e", program], capture_output=True, text=True, timeout=10
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == "__main__": unittest.main()
