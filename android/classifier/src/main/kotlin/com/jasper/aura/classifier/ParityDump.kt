package com.jasper.aura.classifier

import java.io.File

/**
 * Dumps this port's output for every case in `classifier/tests/fixtures/parity_cases.json`
 * as JSON on stdout, in the same shape as the fixture's `cases` array.
 *
 *     . scripts/android_env.sh
 *     cd android/classifier && gradle -q run > /tmp/kotlin_parity.json
 *
 * `ParityTest` is the primary proof and runs under `gradle test`. This exists for the
 * stronger form: a *third-party* differ. `tools/parity/check_parity.py` already has a
 * `verify` mode that compares Python against a transliteration; a mode that diffs this dump
 * against the Python reference would make the comparison independent of any assertion this
 * module writes about itself. That extension lives in `tools/parity/`, which this
 * workstream does not own — see the ISSUES section of the accompanying report.
 *
 * Output is deliberately field-for-field mirrored on the fixture rather than pretty, so a
 * diff of the two files is readable.
 */
fun main(args: Array<String>) {
    val repoRoot = args.firstOrNull()
        ?: System.getProperty("aura.repo.root")
        ?: error("usage: ParityDump <repoRoot>  (or set -Daura.repo.root)")
    val root = File(repoRoot)
    val model = File(root, "classifier/models/nb_v0.json")
    val fixture = File(root, "classifier/tests/fixtures/parity_cases.json")
    require(model.isFile) { "missing model: $model" }
    require(fixture.isFile) { "missing fixture: $fixture" }

    val clf = AuraClassifier.fromFile(model)
    val doc = Json.parse(fixture.readText(Charsets.UTF_8)).asObject("<fixture>")
    val cases = doc["cases"].asArray("cases")

    val out = StringBuilder()
    out.append("{\n")
    out.append(""" "generator": "android/classifier ParityDump.kt",""").append('\n')
    out.append(""" "implementation": "kotlin",""").append('\n')
    out.append(""" "model_file": """).append(jsonString(model.path)).append(",\n")
    out.append(""" "cases": [""").append('\n')

    for ((i, raw) in cases.withIndex()) {
        val c = raw.asObject("cases[]")
        val name = c["name"].asString("name")
        val text = c["text"].asString("text")

        val feats = AuraFeaturizer.featurize(text, clf.model.binary)
        val kept = clf.features(text)
        val r = clf.classify(text)

        out.append("  {\n")
        out.append("""   "name": """).append(jsonString(name)).append(",\n")
        out.append("""   "n_features": """).append(feats.size).append(",\n")
        out.append("""   "n_features_in_vocab": """).append(kept.size).append(",\n")
        out.append("""   "log_scores": """).append(
            jsonNumberMap(r.classes.mapIndexed { k, cls -> cls to r.logScores[k] })
        ).append(",\n")
        out.append("""   "probs": """).append(
            jsonNumberMap(r.classes.mapIndexed { k, cls -> cls to r.probabilities[k] })
        ).append(",\n")
        out.append("""   "argmax": """).append(jsonString(r.predictedClass)).append(",\n")
        out.append("""   "raw_score": """).append(repr(r.rawScore)).append(",\n")
        out.append("""   "score": """).append(repr(r.score)).append(",\n")
        out.append("""   "nudge": """).append(clf.nudge(text)).append('\n')
        out.append("  }").append(if (i == cases.size - 1) "\n" else ",\n")
    }
    out.append(" ]\n}\n")
    print(out)
}

/**
 * `Double.toString()` in Kotlin/Java and `repr(float)` in Python both emit the shortest
 * decimal that round-trips, so the two agree except on spelling: Java writes `1.0E-5` and
 * `Infinity`, Python writes `1e-05` and `Infinity` is not valid JSON at all. Normalizing to
 * the JSON exponent form keeps the dump machine-readable by `json.load`.
 */
private fun repr(d: Double): String {
    if (d.isNaN() || d.isInfinite()) return "null"
    return d.toString().replace("E", "e")
}

private fun jsonNumberMap(pairs: List<Pair<String, Double>>): String =
    pairs.sortedBy { it.first }.joinToString(", ", "{", "}") {
        "${jsonString(it.first)}: ${repr(it.second)}"
    }

/** Minimal JSON string escaper. ASCII-safe output, so the dump is byte-comparable. */
private fun jsonString(s: String): String {
    val sb = StringBuilder(s.length + 2)
    sb.append('"')
    for (ch in s) {
        when {
            ch == '"' -> sb.append("\\\"")
            ch == '\\' -> sb.append("\\\\")
            ch == '\n' -> sb.append("\\n")
            ch == '\r' -> sb.append("\\r")
            ch == '\t' -> sb.append("\\t")
            ch.code < 0x20 || ch.code > 0x7E -> sb.append("\\u%04x".format(ch.code))
            else -> sb.append(ch)
        }
    }
    sb.append('"')
    return sb.toString()
}
