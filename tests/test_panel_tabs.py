"""Check the module layout and run the panel's tab navigation in Node."""
import json
import re
import shutil
import subprocess
import unittest

from test_operation_feedback import ROOT, function

PANEL = ROOT / "ToolPanel.qml"
TAB_BAR = ROOT / "Ui" / "PanelTabs.qml"
OMARCHY_MODULES = [
    "disk-tiles", "exe-icons", "exe-proton", "proton-saves", "cleanup",
    "network-ip", "ssh-port", "plugins", "web-devices",
]
WINDOWS_MODULES = ["windows-vm", "windows-disks", "usb-windows"]
MODULES = [
    {"id": module, "tab": tab}
    for tab, ids in (("omarchy", OMARCHY_MODULES), ("windows", WINDOWS_MODULES))
    for module in ids
]
PREAMBLE = f"""
const assert = require('node:assert/strict');
const unavailable = new Set();
const root = {{
  modules: {json.dumps(MODULES)},
  tabs: [{{id: 'omarchy', title: 'Sistema'}}, {{id: 'windows', title: 'Windows VM'}}],
  current: null,
  currentTab: 'omarchy',
  cursorIndex: -1,
  error: '',
  feedback: '',
  typing: false,
  moduleAvailable: id => !unavailable.has(id)
}};
const windowsDisks = root.modules.find(module => module.id === 'windows-disks');
"""
NAVIGATION = (
    "tabModules", "availableTabs", "shownTabId", "selectTab", "cycleTab",
    "openModule", "back", "resetView",
)


SECTIONS = [
    ("Windows y Proton", ["disk-tiles", "exe-icons", "exe-proton", "proton-saves"]),
    ("Sistema", ["cleanup", "network-ip", "ssh-port"]),
    ("Extensiones", ["plugins", "web-devices"]),
]


def module_button():
    return PANEL.read_text().split("component ModuleButton:", 1)[1]


class PanelLayout(unittest.TestCase):
    def test_layout_tokens(self):
        style = (ROOT / "Commons" / "Style.qml").read_text()
        for name, key, value in (
            ("listRowHeight", "list-row-height", 52),
            ("listRowHeightSingle", "list-row-height-single", 44),
            ("listIconSize", "list-icon-size", 28),
            ("tabHeight", "tab-height", 32),
            ("contentMaxWidth", "content-max-width", 600),
            ("contentMinWidth", "content-min-width", 440),
            ("popupRowHeight", "popup-row-height", 28),
        ):
            with self.subTest(token=name):
                self.assertIn(f'{name}: root.spacingSize("{key}", {value})', style)
        self.assertIn("readonly property int cornerRadius: 0", style)

    def test_window_and_centred_content(self):
        panel = PANEL.read_text()
        self.assertIn("implicitWidth: 560", panel)
        self.assertIn("implicitHeight: 720", panel)
        self.assertIn("width: Math.max(Style.spacing.contentMinWidth, "
                      "Math.min(Style.spacing.contentMaxWidth, scroller.width))", panel)
        self.assertIn("x: Math.max(0, (scroller.width - width) / 2)", panel)
        self.assertRegex(panel, r"minimumSize:\s*Qt\.size\(\s*Style\.spacing\.contentMinWidth\s*"
                                r"\+\s*2\s*\*\s*Style\.spacing\.panelPadding\s*,")

    def test_module_rows(self):
        panel = PANEL.read_text()
        self.assertIn("spacing: Style.spacing.listGap", panel)
        button = module_button()
        height = re.search(r"implicitHeight: ([\s\S]*?)\n    radius:", button)[1]
        self.assertIn('hint !== "" ? Style.spacing.listRowHeight : Style.spacing.listRowHeightSingle', height)
        self.assertIn("Style.spacing.listRowPaddingY", height)
        self.assertNotIn("Style.spacing.popupRowHeight", height)
        self.assertIn("font.pixelSize: Style.font.subtitle\n        font.weight: Font.DemiBold", button)
        self.assertIn("font.pixelSize: Style.font.bodySmall", button)

    def test_busy_row_keeps_its_description_and_height(self):
        # The feedback is empty until the action ends; the row must fall back to
        # the description so the hint stays non-empty and the row stays 52 px.
        # The order itself runs in Node (PanelNavigation.test_row_hint_order).
        panel = PANEL.read_text()
        self.assertRegex(panel, r"\bhint:\s*root\.rowHint\(modelData\)")
        self.assertIn('visible: entry.hint !== ""', module_button())

    def test_installed_is_a_pill_not_the_focus_colour(self):
        button = module_button()
        self.assertNotIn('"selected"', button)
        self.assertNotIn('"focus" :', button.split("readonly property string themeState:", 1)[1].split("\n", 1)[0])
        self.assertIn('Border.controlSpec("focus") : Border.controlSpec("normal")', button)
        self.assertIn("keyboardFocus: activeFocus || hasCursor", button)
        self.assertIn('statusText: modelData.installable === true && parent.on ? "● " + root.t("Instalado") : ""',
                      PANEL.read_text())

    def test_row_icon_falls_back_to_the_initial(self):
        panel = PANEL.read_text()
        self.assertIn('readonly property string iconFont: "JetBrainsMono Nerd Font"', panel)
        self.assertIn("Qt.fontFamilies().indexOf(iconFont) >= 0", panel)
        self.assertIn("return module.title.charAt(0).toUpperCase()", panel)
        details = re.findall(r'^    "([\w-]+)": \{ icon: 0x[0-9A-F]+, description: root\.t\("[^"]+"\) \}',
                             panel, re.MULTILINE)
        self.assertEqual(details, [module["id"] for module in MODULES])

    def test_tabs_are_a_segmented_switch(self):
        tabs = TAB_BAR.read_text()
        self.assertIn("implicitHeight: Style.spacing.tabHeight", tabs)
        self.assertIn("text: tab.modelData.title\n", tabs)
        self.assertNotIn("toUpperCase", tabs)
        self.assertIn("font.pixelSize: Style.font.body", tabs)
        self.assertIn('activeFocus ? Border.controlSpec("focus")', tabs)

    def test_sections_group_the_system_tab_in_module_order(self):
        panel = PANEL.read_text()
        sections = re.findall(r'\{ tab: "(\w+)", title: root\.t\("([^"]+)"\), ids: \[([^\]]*)\] \}', panel)
        self.assertEqual([(tab, title, re.findall(r'"([^"]+)"', ids)) for tab, title, ids in sections],
                         [("omarchy", title, ids) for title, ids in SECTIONS])
        self.assertEqual([module for _, ids in SECTIONS for module in ids], OMARCHY_MODULES)

    def test_new_strings_are_translated(self):
        english = json.loads((ROOT / "i18n" / "messages.json").read_text())["en"]
        panel = PANEL.read_text()
        strings = [title for title, _ in SECTIONS] + ["Instalado"] + re.findall(
            r'description: root\.t\("([^"]+)"\)', panel)
        self.assertLessEqual(len(set(strings) - {"Sistema"}), 15)
        for source in strings:
            with self.subTest(source=source):
                self.assertTrue(english.get(source), f"missing English for {source!r}")

    def test_tab_key_is_left_to_focus_and_panel_switching(self):
        self.assertTrue(TAB_BAR.is_file(), "The focusable tab bar is missing")
        for source in (PANEL.read_text(), TAB_BAR.read_text()):
            for hook in ("Keys.onTabPressed", "Keys.onBacktabPressed", "Qt.Key_Tab"):
                self.assertNotIn(hook, source)

    def test_arrows_switch_tabs_only_on_the_list(self):
        handler = re.search(r"onMoveRequested:\s*function\(dx, dy\)\s*\{([^}]*)\}", PANEL.read_text())
        self.assertIsNotNone(handler)
        self.assertRegex(handler[1], r"root\.current === null\)\s*root\.cycleTab\(dx\)")

    def test_up_down_returns_focus_so_enter_opens_the_module(self):
        handler = re.search(r"onMoveRequested:\s*function\(dx, dy\)\s*\{([^}]*)\}", PANEL.read_text())
        self.assertIsNotNone(handler)
        self.assertRegex(handler[1], r"dy !== 0 && root\.current === null\)\s*keyCatcher\.forceActiveFocus\(\)")

    def test_tab_model_only_changes_with_its_ids(self):
        panel = PANEL.read_text()
        self.assertRegex(panel, r"readonly property string visibleTabIds:")
        self.assertRegex(panel, r"readonly property var visibleTabs: tabs\.filter\([\s\S]*?visibleTabIds")

    def test_mouse_back_button_goes_back(self):
        self.assertRegex(PANEL.read_text(), r"TapHandler\s*\{[^}]*acceptedButtons:\s*Qt\.BackButton"
                                          r"[^}]*onTapped:\s*root\.back\(\)")

    def test_tabs_component_is_registered(self):
        self.assertIn("PanelTabs 1.0 PanelTabs.qml", (ROOT / "Ui" / "qmldir").read_text().splitlines())
        self.assertRegex(PANEL.read_text(), r"PanelTabs\s*\{[^}]*model:\s*root\.visibleTabs")

    def test_no_user_text_mentions_extras(self):
        paths = [
            *(ROOT / "modules").glob("*.qml"),
            ROOT / "i18n" / "messages.json",
            ROOT / "README.md",
            ROOT / "README.es.md",
            *(path for path in (ROOT / "docs").rglob("*") if path.suffix in {".md", ".txt"}),
        ]
        mentions = [
            f"{path.relative_to(ROOT)}:{number}"
            for path in paths
            for number, line in enumerate(path.read_text().splitlines(), 1)
            if "Extras" in line
        ]
        self.assertEqual(mentions, [])

    def test_tabs_hold_the_approved_modules_in_order(self):
        panel = PANEL.read_text()
        entries = re.findall(r'\{ id: "([^"]+)", tab: "(\w+)"', panel)
        self.assertEqual(entries, [(module["id"], module["tab"]) for module in MODULES])
        for removed in ("parent:", "group:", '"extras"', '"Navegador"'):
            self.assertNotIn(removed, panel)

    def test_main_tab_is_always_titled_system(self):
        panel = PANEL.read_text()
        self.assertIn('{ id: "omarchy", title: root.t("Sistema") },', panel)
        self.assertNotRegex(panel, r'title: [^\n]*"Omarchy"')

    def test_readmes_call_the_main_tab_system(self):
        for name, old_tab in (("README.md", "**Omarchy** tab"), ("README.es.md", "pestaña **Omarchy**")):
            with self.subTest(name=name):
                self.assertNotIn(old_tab, (ROOT / name).read_text())

    def test_modules_keep_their_controls(self):
        panel = PANEL.read_text()
        self.assertEqual(set(re.findall(r'\{ id: "([^"]+)"[^\n]*switchable: false', panel)), {
            "windows-vm", "cleanup", "plugins", "ssh-port",
        })
        self.assertEqual(set(re.findall(r'\{ id: "([^"]+)"[^\n]*installable: true', panel)), {
            "windows-disks", "usb-windows", "web-devices", "disk-tiles",
            "exe-icons", "exe-proton", "network-ip",
        })
        self.assertRegex(panel, r'id: "usb-windows"[^\n]*hint: root\.onOmarchy && root\.compositor === "hyprland" \? '
                                r'root\.t\("SUPER \+ ALT \+ U: devolver todo a Linux"\) : ""')


@unittest.skipUnless(shutil.which("node"), "Node is required to execute QML JavaScript (installed in CI)")
class PanelNavigation(unittest.TestCase):
    def run_navigation(self, checks):
        panel = PANEL.read_text()
        functions = "\n".join(function(panel, name) for name in NAVIGATION)
        result = subprocess.run(  # noqa: S603
            [shutil.which("node"), "-e", PREAMBLE + functions + checks],
            capture_output=True, text=True, timeout=10, check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_tab_modules_hide_unavailable(self):
        self.run_navigation("""
unavailable.add('windows-vm');
assert.deepEqual(root.tabModules('windows').map(module => module.id), ['windows-disks', 'usb-windows']);
""")

    def test_open_module_sets_its_tab(self):
        self.run_navigation("""
root.openModule(windowsDisks);
assert.equal(root.current, windowsDisks);
assert.equal(root.currentTab, 'windows');
root.error = 'An error';
root.typing = true;
root.cursorIndex = 1;
root.back();
assert.equal(root.current, null);
assert.equal(root.currentTab, 'windows');
assert.equal(root.error, '');
assert.equal(root.typing, false);
assert.equal(root.cursorIndex, -1);
""")

    def test_back_on_list_does_nothing(self):
        self.run_navigation("""
root.currentTab = 'windows';
root.cursorIndex = 1;
root.error = 'An error';
root.back();
assert.equal(root.current, null);
assert.equal(root.currentTab, 'windows');
assert.equal(root.cursorIndex, 1);
assert.equal(root.error, 'An error');
""")

    def test_cycle_tab_clamps(self):
        self.run_navigation("""
root.cursorIndex = 1;
root.cycleTab(1);
assert.equal(root.currentTab, 'windows');
assert.equal(root.cursorIndex, -1);
root.cycleTab(1);
assert.equal(root.currentTab, 'windows');
root.cycleTab(-1);
assert.equal(root.currentTab, 'omarchy');
root.cycleTab(-1);
assert.equal(root.currentTab, 'omarchy');
""")

    def test_empty_tab_is_hidden_and_falls_back(self):
        self.run_navigation("""
for (const id of ['windows-vm', 'windows-disks', 'usb-windows']) unavailable.add(id);
root.currentTab = 'windows';
assert.deepEqual(root.availableTabs().map(tab => tab.id), ['omarchy']);
assert.equal(root.shownTabId(), 'omarchy');
root.cycleTab(1);
root.selectTab('windows');
assert.equal(root.currentTab, 'windows');
assert.equal(root.shownTabId(), 'omarchy');
""")

    def test_empty_omarchy_falls_back_to_first_available_tab(self):
        self.run_navigation(f"""
for (const id of {json.dumps(OMARCHY_MODULES)}) unavailable.add(id);
root.currentTab = 'omarchy';
assert.deepEqual(root.availableTabs().map(tab => tab.id), ['windows']);
assert.equal(root.shownTabId(), 'windows');
""")

    def test_reset_view_returns_to_omarchy(self):
        self.run_navigation("""
root.openModule(windowsDisks);
root.cursorIndex = 1;
root.typing = true;
root.error = 'An error';
root.feedback = 'Done';
root.resetView();
assert.equal(root.currentTab, 'omarchy');
assert.equal(root.current, null);
assert.equal(root.cursorIndex, -1);
assert.equal(root.typing, false);
assert.equal(root.error, '');
assert.equal(root.feedback, '');
""")

    def test_section_titles(self):
        sections = [{"tab": "omarchy", "title": title, "ids": ids} for title, ids in SECTIONS]
        self.run_navigation(
            f"root.sections = {json.dumps(sections)};\n"
            + function(PANEL.read_text(), "sectionTitle") + """
assert.equal(root.sectionTitle('proton-saves'), 'Windows y Proton');
assert.equal(root.sectionTitle('network-ip'), 'Sistema');
assert.equal(root.sectionTitle('web-devices'), 'Extensiones');
assert.equal(root.sectionTitle('windows-vm'), '');
""")

    def run_feedback(self, checks):
        panel = PANEL.read_text()
        self.run_navigation(
            "root.t = text => text; root.busy = false; root.activeAction = [];\n"
            "root.status = {modules: {}};\n"
            "root.moduleDetails = {'exe-icons': {description: 'Icon description'}, "
            "'disk-tiles': {description: 'Disk description'}};\n"
            "Object.defineProperty(root, 'listModules', "
            "{get() { return root.tabModules(root.shownTabId()); }});\n"
            + "\n".join(function(panel, name) for name in
                        ("moduleStatus", "diskTilesMessage", "rowHint"))
            + "\n" + checks
        )

    def test_row_hint_order(self):
        # Busy feedback, then the disk-tiles message, then the hint, then the description.
        self.run_feedback("""
const icons = {id: 'exe-icons'};
const disks = {id: 'disk-tiles'};
const usb = {id: 'usb-windows', hint: 'Usb hint'};
assert.equal(root.rowHint(icons), 'Icon description');
assert.equal(root.rowHint(usb), 'Usb hint');
assert.equal(root.rowHint({id: 'nothing'}), '');

root.busy = true; root.activeAction = ['exe-icons', 'enable'];
assert.equal(root.rowHint(icons), 'Icon description', 'empty feedback keeps the description');
root.feedback = 'Working';
assert.equal(root.rowHint(icons), 'Working');
assert.equal(root.rowHint(usb), 'Usb hint', 'only the busy row shows the feedback');
root.busy = false;
assert.equal(root.rowHint(icons), 'Icon description', 'feedback leaves the row once idle');

assert.equal(root.rowHint(disks), 'Disk description');
root.status.modules['disk-tiles'] = {enabled: true, applied: true, ready: true};
assert.equal(root.rowHint(disks), 'Vista lista para usar.');
root.busy = true; root.activeAction = ['disk-tiles', 'enable'];
assert.equal(root.rowHint(disks), 'Working', 'busy feedback beats the disk message');
root.feedback = '';
assert.equal(root.rowHint(disks), 'Vista lista para usar.');
""")

    def test_feedback_line_is_never_hidden_by_the_row(self):
        # The busy row elides to one line, so the full feedback must stay below.
        panel = PANEL.read_text()
        self.assertNotIn("feedbackInRow", panel)
        match = re.search(r'Text \{[^{}]*?text:\s*root\.feedback\b[^{}]*\}', panel)
        self.assertIsNotNone(match)
        self.assertRegex(match.group(0), r'visible:\s*root\.feedback\s*!==\s*""\s*\n')
        self.assertIn("wrapMode: Text.Wrap", match.group(0))

    def test_ipc_list_keeps_tab_order_without_flat_map(self):
        # Quickshell's QML engine has no Array.prototype.flatMap; Node does.
        panel = PANEL.read_text()
        self.assertNotIn("flatMap", panel)
        match = re.search(r"function list\(\): string \{", panel)
        depth, position = 1, match.end()
        while depth:
            depth += (panel[position] == "{") - (panel[position] == "}")
            position += 1
        body = panel[match.end():position - 1]
        expected = ",".join(OMARCHY_MODULES + ["windows-disks", "usb-windows"])
        self.run_navigation(
            "delete Array.prototype.flatMap;\n"
            "const list = function() {" + body + "};\n"
            "unavailable.add('windows-vm');\n"
            f"assert.equal(list(), {json.dumps(expected)});\n"
        )
