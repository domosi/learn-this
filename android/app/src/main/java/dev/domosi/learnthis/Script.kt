package dev.domosi.learnthis

/** What is being said right now: one sentence, and the part of it to highlight ([from] until [to]). */
class Caption(val text: String, val from: Int, val to: Int)

/**
 * The text of one recording, cut into sentences and words, to show the sentence being said and to
 * highlight the word.
 *
 * The recordings carry no word timings, so the place is estimated: each word gets a share of the
 * recording's length by its number of letters, with extra for the pause after a comma, a sentence
 * and a paragraph. That follows the voice closely but not exactly.
 *
 * A line may start with a label ended by a tab ("Anna:\t…", the speaker of a dialogue line); the
 * label is shown but not spoken.
 */
class Script(raw: String) {
    private class Token(val start: Int, val end: Int, val sentence: Int) { var until = 0f }
    private class Sentence(val start: Int, var end: Int)

    private val text = raw.replace('\t', ' ')
    private val tokens = ArrayList<Token>()
    private val sentences = ArrayList<Sentence>()

    init {
        val weights = ArrayList<Float>()
        var lineStart = 0
        val lines = raw.split('\n')
        for ((n, line) in lines.withIndex()) {
            val tab = line.indexOf('\t')
            var open: Sentence? = null
            val found = WORD.findAll(line, tab + 1).toList()
            for ((k, m) in found.withIndex()) {
                val start = lineStart + m.range.first
                val end = lineStart + m.range.last + 1
                var s = open
                if (s == null) {
                    // the line's first sentence starts at its label, when it has one
                    s = Sentence(if (k == 0 && tab >= 0) lineStart else start, end)
                    sentences.add(s)
                    open = s
                }
                s.end = end
                tokens.add(Token(start, end, sentences.size - 1))
                val word = m.value
                val lastOfLine = k == found.size - 1
                var weight = word.count { it.isLetterOrDigit() }.coerceAtLeast(1) + 1f
                when {
                    ENDS_SENTENCE.containsMatchIn(word) -> { weight += 7f; open = null }
                    word.last() in ",;:" -> weight += 3f
                    lastOfLine -> weight += 4f
                }
                if (lastOfLine && lines.getOrNull(n + 1)?.isBlank() == true) weight += 5f   // a new paragraph follows
                weights.add(weight)
            }
            lineStart += line.length + 1
        }
        val total = weights.sum()
        var sum = 0f
        for ((i, t) in tokens.withIndex()) { sum += weights[i]; t.until = sum / total }
    }

    /** The word being said when this fraction (0…1) of the recording has played; -1 for an empty text. */
    fun indexAt(fraction: Float): Int {
        if (tokens.isEmpty()) return -1
        val i = tokens.indexOfFirst { it.until >= fraction }
        return if (i < 0) tokens.size - 1 else i
    }

    fun caption(index: Int): Caption? {
        val t = tokens.getOrNull(index) ?: return null
        val s = sentences[t.sentence]
        return Caption(text.substring(s.start, s.end), t.start - s.start, t.end - s.start)
    }

    private companion object {
        val WORD = Regex("\\S+")
        val ENDS_SENTENCE = Regex("[.!?…][\"'”’)\\]]*$")
    }
}
