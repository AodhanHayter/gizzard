# Used by "mix format"
[
  import_deps: [:ash, :phoenix, :phoenix_live_view],
  plugins: [Phoenix.LiveView.HTMLFormatter],
  # `solid` reads like `attr`. Applications get the same with `import_deps: [:gizzard]`.
  locals_without_parens: [solid: 1, solid: 2],
  export: [locals_without_parens: [solid: 1, solid: 2]],
  inputs: ["{mix,.formatter}.exs", "{config,lib,test}/**/*.{ex,exs}"]
]
