# Used by "mix format"
[
  import_deps: [:ash, :phoenix, :phoenix_live_view],
  plugins: [Phoenix.LiveView.HTMLFormatter],
  # These read like `attr`. Applications get the same with `import_deps: [:gizzard]`.
  locals_without_parens: [event: 2, event: 3, push: 2, solid: 1, solid: 2],
  export: [locals_without_parens: [event: 2, event: 3, push: 2, solid: 1, solid: 2]],
  inputs: ["{mix,.formatter}.exs", "{config,lib,test}/**/*.{ex,exs}"]
]
