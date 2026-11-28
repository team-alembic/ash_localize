# The `translations` DSL of `AshLocalize.Translations`, exported so a consuming
# project that imports this one's formatter writes it without parentheses. Kept in
# step with the DSL by `mix spark.formatter`, which CI runs with `--check`.
spark_locals_without_parens = [
  actor_locale: 1,
  container: 1,
  default_locale: 1,
  locales: 1,
  tenants: 1,
  translates: 1
]

[
  import_deps: [:ash],
  inputs: ["{mix,.formatter}.exs", "{config,lib,test}/**/*.{ex,exs}"],
  locals_without_parens: spark_locals_without_parens,
  export: [locals_without_parens: spark_locals_without_parens]
]
