if Code.ensure_loaded?(Localize.Translate) do
  defmodule AshLocalize.Translations.Verifiers.VerifyTranslations do
    @moduledoc """
    Checks a resource's `translations` section when it compiles.

    It reports, as a `Spark.Error.DslError`:

    * an attribute named in `translates` that the resource does not define,

    * a container attribute that is also named in `translates`, or that the resource
      declares with a type other than `AshLocalize.Types.Translations`, or

    * a literal `default_locale` or `locales` entry that is not a valid locale, or

    * a field policy that covers a translated attribute but not the translations
      attribute and that attribute's `translated_<field>` calculation, which would still
      show the text the policy hides.

    Spark reports a verifier's error as a compile-time warning, so it fails a build
    compiled with `mix compile --warnings-as-errors`.

    """

    use Spark.Dsl.Verifier

    alias Ash.Resource.Info
    alias Spark.Dsl.Verifier
    alias Spark.Error.DslError

    @impl Spark.Dsl.Verifier
    def verify(dsl) do
      module = Verifier.get_persisted(dsl, :module)
      translates = Verifier.get_option(dsl, [:translations], :translates, [])
      container = Verifier.get_option(dsl, [:translations], :container, :translations)
      default_locale = Verifier.get_option(dsl, [:translations], :default_locale)
      locales = Verifier.get_option(dsl, [:translations], :locales)

      with :ok <- verify_translates(dsl, module, translates),
           :ok <- verify_container(dsl, module, container, translates),
           :ok <- verify_locale(module, :default_locale, default_locale),
           :ok <- verify_locales(module, locales) do
        verify_field_policies(dsl, module, translates, container)
      end
    end

    # A field policy that hides a translated attribute must hide its translations too:
    # the translations attribute holds the text and the calculation reads it, so leaving
    # either out of the policy shows what it means to hide. A policy over every field,
    # `:*`, covers them.
    defp verify_field_policies(dsl, module, translates, container) do
      dsl
      |> Verifier.get_entities([:field_policies])
      |> Enum.flat_map(&uncovered_fields(&1, translates, container))
      |> Enum.uniq()
      |> report_uncovered(module)
    end

    defp uncovered_fields(%{fields: fields}, translates, container) when is_list(fields) do
      if :* in fields do
        []
      else
        translates
        |> Enum.filter(&(&1 in fields))
        |> Enum.flat_map(
          &[container, AshLocalize.Translations.Info.translated_calculation_name(&1)]
        )
        |> Enum.reject(&(&1 in fields))
      end
    end

    defp uncovered_fields(_field_policy, _translates, _container) do
      []
    end

    defp report_uncovered([], _module) do
      :ok
    end

    defp report_uncovered(missing, module) do
      dsl_error(
        module,
        [:field_policies],
        "a field policy covers a translated attribute but not #{inspect(missing)}, " <>
          "which would still show its translations; add them to the same field policy"
      )
    end

    defp verify_translates(dsl, module, translates) do
      missing = Enum.filter(translates, &is_nil(Info.attribute(dsl, &1)))

      case missing do
        [] ->
          :ok

        [_ | _] ->
          dsl_error(
            module,
            [:translations, :translates],
            "#{inspect(module)} does not define the translated attributes #{inspect(missing)}"
          )
      end
    end

    defp verify_container(dsl, module, container, translates) do
      attribute = Info.attribute(dsl, container)

      cond do
        container in translates ->
          dsl_error(
            module,
            [:translations, :container],
            "the container #{inspect(container)} cannot also be a translated attribute"
          )

        attribute.type != AshLocalize.Types.Translations ->
          dsl_error(
            module,
            [:translations, :container],
            "#{inspect(module)} declares #{inspect(container)} with type #{inspect(attribute.type)}; " <>
              "the container must be AshLocalize.Types.Translations, so leave it to the extension"
          )

        true ->
          :ok
      end
    end

    defp verify_locales(module, locales) when is_list(locales) do
      Enum.reduce_while(locales, :ok, fn locale, :ok ->
        case verify_locale(module, :locales, locale) do
          :ok -> {:cont, :ok}
          error -> {:halt, error}
        end
      end)
    end

    defp verify_locales(_module, _locales) do
      :ok
    end

    # A locale given as a function, or no locale, is resolved at runtime.
    defp verify_locale(_module, _option, nil) do
      :ok
    end

    defp verify_locale(_module, _option, {_module_name, _function, _arguments}) do
      :ok
    end

    defp verify_locale(module, option, locale) do
      case Localize.Translate.locale_id(locale) do
        {:ok, _locale_id} ->
          :ok

        {:error, _exception} ->
          dsl_error(module, [:translations, option], "#{inspect(locale)} is not a valid locale")
      end
    end

    defp dsl_error(module, path, message) do
      {:error, DslError.exception(module: module, path: path, message: message)}
    end
  end
end
