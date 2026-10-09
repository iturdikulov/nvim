; extends

; <i18n> blocks in Vue SFC (vue-i18n) — JSON messages
((element
  (start_tag
    (tag_name) @_tag)
  (text) @injection.content)
  (#eq? @_tag "i18n")
  (#set! injection.language "json"))
