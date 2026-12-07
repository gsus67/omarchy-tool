.pragma library

// Progress model for long operations (#39). Pure functions so tests/
// can run them in Node: the panel keeps one model while an action runs and
// draws it with Ui/ProgressStrip.qml.
//
// An action may print lines like these on stdout:
//   gfa-progress: 40 Descargando GE-Proton
//   gfa-progress: - Comprobando paquetes
// The number is the percent (0-100); "-" or "?" means it is not known, and
// the strip shows an indeterminate bar. Any other line is ignored.

var PREFIX = "gfa-progress:"
var MAX_STEP = 160

function start(nowMs, step) {
  return { step: cleanStep(step), percent: -1, startedAt: nowMs }
}

// Keeps the step to one short line without control characters.
function cleanStep(text) {
  var line = String(text === undefined || text === null ? "" : text)
    .replace(/[\u0000-\u001f\u007f]+/g, " ").replace(/\s+/g, " ").trim()
  return line.length > MAX_STEP ? line.slice(0, MAX_STEP - 1) + "…" : line
}

// Returns {percent, step} for a progress line, null for any other line.
// percent is -1 when unknown; step is "" when the line has none.
function parseLine(line) {
  var text = String(line === undefined || line === null ? "" : line).trim()
  if (text.indexOf(PREFIX) !== 0) return null
  var match = /^(\d{1,3}(?:\.\d+)?|-|\?)(?:\s+([\s\S]*))?$/.exec(text.slice(PREFIX.length).trim())
  if (!match) return null
  var percent = -1
  if (match[1] !== "-" && match[1] !== "?") percent = Math.max(0, Math.min(100, Math.floor(Number(match[1]))))
  return { percent: percent, step: cleanStep(match[2]) }
}

// A new model after one stdout line; the same model when the line is not progress.
// translate turns a backend step into the panel language (root.t).
function update(model, line, translate) {
  var parsed = parseLine(line)
  if (!model || !parsed) return model
  var step = parsed.step === "" ? model.step : (translate ? cleanStep(translate(parsed.step)) : parsed.step)
  return { step: step, percent: parsed.percent, startedAt: model.startedAt }
}

function indeterminate(model) {
  return !model || model.percent < 0
}

// Fraction for the bar width, 0..1 (0 while indeterminate).
function fraction(model) {
  return indeterminate(model) ? 0 : model.percent / 100
}

function percentText(model) {
  return indeterminate(model) ? "" : model.percent + " %"
}

function pad(value) {
  return value < 10 ? "0" + value : String(value)
}

// m:ss, or h:mm:ss after an hour.
function elapsedText(model, nowMs) {
  var seconds = model ? Math.max(0, Math.floor((nowMs - model.startedAt) / 1000)) : 0
  var hours = Math.floor(seconds / 3600)
  var minutes = Math.floor(seconds / 60) % 60
  var rest = pad(seconds % 60)
  return hours > 0 ? hours + ":" + pad(minutes) + ":" + rest : minutes + ":" + rest
}

// One line: step · percent · elapsed. fallbackStep is used while the action
// has not named a step (root.t("Trabajando…")).
function label(model, nowMs, fallbackStep) {
  var parts = [model && model.step ? model.step : (fallbackStep || "")]
  var percent = percentText(model)
  if (percent !== "") parts.push(percent)
  parts.push(elapsedText(model, nowMs))
  return parts.filter(function(part) { return part !== "" }).join(" · ")
}
