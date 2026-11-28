if Code.ensure_loaded?(Localize.Translate) do
  defmodule AshLocalize.Translations.RuntimeLocales do
    @moduledoc false

    # The checks the type cannot make, because they need the changeset or the record:
    # a `locales` function is called with the changeset, and a `default_locale` function
    # with the record as the change leaves it. Shared by the write changes and by the
    # validation the extension adds for whole-map writes, so every write is held to the
    # same rules.

    alias Ash.Resource.Info
    alias AshLocalize.Types.Translations
    alias Spark.Dsl.Extension

    @doc """
    Returns whether the resource's `locales` or `default_locale` is a function.
    """
    @spec function_options?(Ash.Resource.t()) :: boolean()
    def function_options?(resource) do
      function?(option(resource, :locales)) or function?(option(resource, :default_locale))
    end

    @doc """
    Checks the locales a change writes against a `locales` function and a
    `default_locale` function. Returns `:ok` or `{:error, message}`.
    """
    @spec check(Ash.Changeset.t(), [atom()]) :: :ok | {:error, String.t()}
    def check(changeset, locale_ids) do
      with :ok <- permitted_locales(changeset, locale_ids) do
        not_default_locale(changeset, locale_ids)
      end
    end

    @doc false
    # A `translations` option as written. Read through Spark rather than the generated
    # `AshLocalize.Translations.Info` functions, whose specs type an `:mfa` option's
    # arguments as an arity, so dialyzer would rule out the function form.
    @spec option(Ash.Resource.t(), :locales | :default_locale | :tenants) :: term()
    def option(resource, name) do
      Extension.get_opt(resource, [:translations], name, nil)
    end

    defp function?({_module, _function, _arguments}) do
      true
    end

    defp function?(_option) do
      false
    end

    # A literal list is enforced by the type; a function is called with the changeset.
    defp permitted_locales(changeset, locale_ids) do
      case option(changeset.resource, :locales) do
        {module, function, arguments} ->
          permitted = permitted_locale_ids(apply(module, function, [changeset | arguments]))
          first_unpermitted(locale_ids, permitted)

        _literal_or_none ->
          :ok
      end
    end

    defp permitted_locale_ids(locales) when is_list(locales) do
      Enum.flat_map(locales, &locale_id/1)
    end

    defp permitted_locale_ids(_locales) do
      []
    end

    defp locale_id(locale) do
      case Translations.locale_id(locale) do
        {:ok, locale_id} -> [locale_id]
        {:error, _message} -> []
      end
    end

    defp first_unpermitted(locale_ids, permitted) do
      case Enum.reject(locale_ids, &(&1 in permitted)) do
        [] ->
          :ok

        [locale_id | _rest] ->
          {:error, "#{locale_id} is not one of the locales this record holds"}
      end
    end

    # A literal default is enforced by the type; a function is called with the record as
    # the change leaves it, so a default that depends on an attribute set in the same
    # action, such as the tenant, is resolved from its new value.
    defp not_default_locale(changeset, locale_ids) do
      if function?(option(changeset.resource, :default_locale)) do
        check_default_locale(changeset, locale_ids)
      else
        :ok
      end
    end

    defp check_default_locale(changeset, locale_ids) do
      default = default_locale(changeset)

      if is_nil(default) or default not in locale_ids do
        :ok
      else
        {:error, "#{default} is the default locale, whose text belongs in the base attributes"}
      end
    end

    @doc """
    Returns the record's default locale, as the change leaves it, as a CLDR locale id,
    or `nil`. A `default_locale` function is called with the record, holding the
    changeset's tenant when the tenant attribute is still empty.
    """
    @spec default_locale(Ash.Changeset.t()) :: atom() | nil
    def default_locale(changeset) do
      record =
        case Ash.Changeset.apply_attributes(changeset) do
          {:ok, record} -> record
          {:error, _changeset} -> changeset.data
        end

      record
      |> with_tenant(changeset)
      |> Localize.Translate.default_locale()
    end

    # With attribute multitenancy Ash fills the tenant attribute of a created record after
    # validations run, so it is taken from the changeset's tenant when still empty.
    defp with_tenant(record, %{tenant: nil}) do
      record
    end

    defp with_tenant(record, changeset) do
      resource = changeset.resource
      attribute = tenant_attribute(resource)

      if is_nil(attribute) or not is_nil(Map.get(record, attribute)) do
        record
      else
        Map.put(record, attribute, Ash.ToTenant.to_tenant(changeset.tenant, resource))
      end
    end

    defp tenant_attribute(resource) do
      if Info.multitenancy_strategy(resource) == :attribute do
        Info.multitenancy_attribute(resource)
      end
    end
  end
end
