if Code.ensure_loaded?(Localize.Translate) do
  defmodule AshLocalize.Translations.Info do
    @moduledoc """
    Reads a resource's `translations` options, as set with the `AshLocalize.Translations`
    extension.

    Each option has a function of its own, such as `translations_translates/1` and
    `translations_default_locale/1`, generated from the DSL.

    """

    # `container` has a default, so its generated reader never returns the `:error` its
    # generated spec allows.
    @dialyzer {:nowarn_function, translations_container: 1}

    use Spark.InfoGenerator, extension: AshLocalize.Translations, sections: [:translations]
  end
end
