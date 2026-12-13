; Spell only in comments — not in import paths / string literals.
[
  (comment)
  (html_comment)
] @comment @spell

(string) @nospell
(template_string) @nospell
(string_fragment) @nospell
