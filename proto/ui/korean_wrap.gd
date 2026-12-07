extends RefCounted

# UAX #14 permits a break between Hangul syllables. Keep the word together
# in the text given to the UI while leaving its source and whitespace intact.
const JOINER := "\u2060"


static func keep_words(text: String) -> String:
	var out := PackedStringArray()
	var previous_hangul := false
	for i in text.length():
		var code := text.unicode_at(i)
		var hangul := code >= 0xac00 and code <= 0xd7a3
		if previous_hangul and hangul:
			out.append(JOINER)
		out.append(text[i])
		previous_hangul = hangul
	return "".join(out)
