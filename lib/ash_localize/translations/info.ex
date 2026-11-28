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

    @doc """
    The name of the calculation the extension adds for a translated attribute:
    `translated_<attribute>`.

        iex> AshLocalize.Translations.Info.translated_calculation_name(:name)
        :translated_name

    """
    @spec translated_calculation_name(atom()) :: atom()
    # Called at compile time with an attribute named in a resource's own DSL, so the
    # atoms it makes are bounded by the resource definitions, not by input.
    # sobelow_skip ["DOS.BinToAtom"]
    def translated_calculation_name(attribute) when is_atom(attribute) do
      :"translated_#{attribute}"
    end
  end
end
