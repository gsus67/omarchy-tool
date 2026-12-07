"""The compact progress strip for long operations (#39)."""
import json
import re
import shutil
import subprocess
import unittest

from test_operation_feedback import ROOT, function, progress_library

PANEL = ROOT / "ToolPanel.qml"
STRIP = ROOT / "Ui" / "ProgressStrip.qml"
LIBRARY = ROOT / "Ui" / "progress.js"


def run_node(program):
    # Run repository JavaScript in Node without invoking a shell.
    return subprocess.run(  # noqa: S603
        [shutil.which("node"), "-e", program], capture_output=True, text=True, timeout=10
    )


class ProgressLayout(unittest.TestCase):
    def test_strip_is_four_pixels_and_one_line(self):
        strip = STRIP.read_text()
        self.assertIn("height: 4\n", strip)
        self.assertIn("maximumLineCount: 1", strip)
        self.assertIn("elide: Text.ElideRight", strip)
        self.assertIn("textFormat: Text.PlainText", strip)

    def test_strip_never_takes_focus_or_clicks(self):
        strip = STRIP.read_text()
        self.assertIn("activeFocusOnTab: false", strip)
        for grab in ("MouseArea", "TapHandler", "Keys.", "forceActiveFocus", "Popup", "Dialog"):
            self.assertNotIn(grab, strip)

    def test_indeterminate_sweep_only_runs_while_shown(self):
        strip = STRIP.read_text()
        self.assertIn("running: strip.visible && strip.indeterminate", strip)
        self.assertIn("onWidthChanged: if (sweepAnimation.running) sweepAnimation.restart()", strip)

    def test_panel_shows_it_only_while_busy_and_reads_action_stdout(self):
        panel = PANEL.read_text()
        self.assertIn('import "Ui/progress.js" as Progress', panel)
        # Pinned to the foot of the panel, outside the scrolling column, and
        # hidden (so the sweep and the clock stop) while the window is closed.
        self.assertRegex(panel, r"ProgressStrip\s*\{\s*id: progressStrip\s*"
                                r"visible: root\.opened && root\.busy && root\.progress !== null")
        self.assertLess(panel.index("ProgressStrip {"), panel.index("Flickable {"))
        self.assertIn("anchors.bottom: progressStrip.visible ? progressStrip.top : parent.bottom", panel)
        self.assertIn('fallbackStep: root.t("Trabajando…")', panel)
        self.assertRegex(panel, r"id: actionProc\s*stdout: SplitParser\s*\{\s*onRead: function\(data\) "
                                r"\{ root\.progressLine\(data\) \}")
        self.assertRegex(panel, r"interval: 1000\s*repeat: true\s*"
                                r"running: root\.opened && root\.busy && root\.progress !== null")
        self.assertIn("ProgressStrip 1.0 ProgressStrip.qml", (ROOT / "Ui" / "qmldir").read_text().splitlines())

    def test_no_flat_map_in_qml_or_library(self):
        for path in (PANEL, STRIP, LIBRARY):
            self.assertNotIn("flatMap", path.read_text(), path.name)

    def test_strings_are_translated(self):
        english = json.loads((ROOT / "i18n" / "messages.json").read_text())["en"]
        self.assertEqual(english.get("Trabajando…"), "Working…")
        steps = []
        for path in sorted((ROOT / "bin").rglob("*")):
            if path.is_file() and path.suffix in ("", ".sh"):
                steps += re.findall(r"operation_progress \S+ '([^']+)'", path.read_text(errors="replace"))
        self.assertGreaterEqual(len(steps), 5, "the long actions report their steps")
        for source in steps:
            self.assertTrue(english.get(source), source)


@unittest.skipUnless(shutil.which("node"), "Node is required to execute QML JavaScript (installed in CI)")
class ProgressModel(unittest.TestCase):
    def check(self, body):
        result = run_node("const assert = require('node:assert/strict');\n" + progress_library() + body)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_parse_line(self):
        self.check(r"""
assert.deepEqual(Progress.parseLine('gfa-progress: 40 Descargando GE-Proton'), {percent: 40, step: 'Descargando GE-Proton'});
assert.deepEqual(Progress.parseLine('  gfa-progress: - Comprobando paquetes  '), {percent: -1, step: 'Comprobando paquetes'});
assert.deepEqual(Progress.parseLine('gfa-progress: ?'), {percent: -1, step: ''});
assert.deepEqual(Progress.parseLine('gfa-progress: 250 Too much'), {percent: 100, step: 'Too much'});
assert.deepEqual(Progress.parseLine('gfa-progress: 12.9'), {percent: 12, step: ''});
assert.equal(Progress.parseLine('Downloading 40%'), null);
assert.equal(Progress.parseLine('gfa-progress: soon'), null);
assert.equal(Progress.parseLine('gfa-progress: -5 negative'), null);
assert.equal(Progress.parseLine('x gfa-progress: 4 not at start'), null);
assert.equal(Progress.parseLine(undefined), null);
const noisy = Progress.parseLine('gfa-progress: 1 a\tb\u001b[31m\u0007c ' + 'x'.repeat(400));
assert.doesNotMatch(noisy.step, /[\u0000-\u001f]/);
assert.ok(noisy.step.length <= 160);
assert.ok(noisy.step.endsWith('…'));
""")

    def test_update_keeps_start_and_step(self):
        self.check(r"""
const t = s => ({'Descargando': 'Downloading'})[s] || s;
let model = Progress.start(1000, 'Preparando y activando Proton…');
assert.deepEqual(model, {step: 'Preparando y activando Proton…', percent: -1, startedAt: 1000});
assert.equal(Progress.update(model, 'plain output', t), model, 'other lines leave it alone');
model = Progress.update(model, 'gfa-progress: 25 Descargando', t);
assert.deepEqual(model, {step: 'Downloading', percent: 25, startedAt: 1000});
model = Progress.update(model, 'gfa-progress: 60', t);
assert.deepEqual(model, {step: 'Downloading', percent: 60, startedAt: 1000}, 'a bare percent keeps the step');
model = Progress.update(model, 'gfa-progress: - Instalando', t);
assert.equal(Progress.indeterminate(model), true);
assert.equal(Progress.update(null, 'gfa-progress: 5 x', t), null, 'no model while idle');
""")

    def test_label_fraction_and_elapsed(self):
        self.check(r"""
const model = {step: 'Downloading', percent: 42, startedAt: 0};
assert.equal(Progress.fraction(model), 0.42);
assert.equal(Progress.percentText(model), '42 %');
assert.equal(Progress.elapsedText(model, 5000), '0:05');
assert.equal(Progress.elapsedText(model, 65000), '1:05');
assert.equal(Progress.elapsedText(model, 3723000), '1:02:03');
assert.equal(Progress.elapsedText(model, -9000), '0:00', 'a clock step back never goes negative');
assert.equal(Progress.label(model, 65000, 'Working…'), 'Downloading · 42 % · 1:05');
const open = {step: '', percent: -1, startedAt: 0};
assert.equal(Progress.indeterminate(open), true);
assert.equal(Progress.fraction(open), 0);
assert.equal(Progress.label(open, 3000, 'Working…'), 'Working… · 0:03');
assert.equal(Progress.indeterminate(null), true);
assert.equal(Progress.label(null, 0, ''), '0:00');
""")

    def test_panel_feeds_action_lines_into_the_model(self):
        source = PANEL.read_text()
        self.check(r"""
const root = {t: s => ({'Descargando': 'Downloading'})[s] || s, progress: Progress.start(0, 'Instalar')};
""" + function(source, "progressLine") + r"""
root.progressLine('gfa-progress: 30 Descargando');
assert.deepEqual(root.progress, {step: 'Downloading', percent: 30, startedAt: 0});
root.progressLine('unrelated output');
assert.equal(root.progress.percent, 30);
""")

    def test_translate_ignores_inherited_keys(self):
        source = PANEL.read_text()
        self.check(r"""
const root = {language: 'en', translations: {en: {'Descargando': 'Downloading'}}};
""" + function(source, "t") + r"""
const t = s => root.t(s);
assert.equal(t('Descargando'), 'Downloading');
assert.equal(t('constructor'), 'constructor', 'a step named like an Object key stays as it is');
assert.equal(t('toString'), 'toString');
root.language = '__proto__';
assert.equal(t('Descargando'), 'Descargando');
""")


class ProgressBackend(unittest.TestCase):
    def emit(self, enabled):
        tool = (ROOT / "bin" / "gfa-tool").read_text()
        body = re.search(r"^operation_progress\(\) \{\n.*?^\}\n", tool, re.S | re.M).group(0)
        env = {"PATH": "/usr/bin:/bin", "OPERATION_PROGRESS": "1" if enabled else ""}
        return subprocess.run(  # noqa: S603
            [shutil.which("bash"), "-c", body + "operation_progress 40 'Instalando icoutils'; operation_progress - x"],
            capture_output=True, text=True, timeout=10, env=env, check=True,
        ).stdout

    def test_lines_match_the_panel_format(self):
        self.assertEqual(self.emit(True), "gfa-progress: 40 Instalando icoutils\ngfa-progress: - x\n")

    def test_quiet_outside_long_module_actions(self):
        self.assertEqual(self.emit(False), "")
        tool = (ROOT / "bin" / "gfa-tool").read_text()
        self.assertIn("enable|disable|on|off|install|remove|packages-remove) [[ -t 1 ]] || OPERATION_PROGRESS=1 ;;", tool)


if __name__ == "__main__": unittest.main()
