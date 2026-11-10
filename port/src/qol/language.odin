// The language of the port's own text: the Painel and the notices of its
// features (`[ui] language` in bof4.ini). The game's text is not touched.
package qol

@(private)
Language :: enum u8 {
	Portuguese,
	English,
}

@(private)
LANGUAGE_KEYS := [Language]string {
	.Portuguese = "pt",
	.English    = "en",
}

@(private)
LANGUAGE_TEXT := [Language]string {
	.Portuguese = "Português",
	.English    = "English",
}

// The text in the language chosen.
@(private)
tr :: proc(portuguese, english: string) -> string {
	return config.ui_language == .Portuguese ? portuguese : english
}
