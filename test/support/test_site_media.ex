defmodule AshLocalize.Test.SiteMedia do
  @moduledoc false

  # Base attributes in each site's language, and locales chosen per site.
  use Ash.Resource,
    domain: AshLocalize.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    extensions: [AshLocalize.Translations]

  translations do
    translates [:name]
    container :texts
    default_locale {__MODULE__, :site_locale, []}
    locales {__MODULE__, :site_locales, []}
  end

  # A table per test process, so tests running at once do not see each other's rows.
  ets do
    private? true
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, public?: true
    attribute :site_locale, :string, public?: true
  end

  actions do
    defaults [:read, create: [:name, :site_locale, :texts]]

    update :put_translation do
      argument :locale, :string, allow_nil?: false
      argument :translation, :map, allow_nil?: false
      change AshLocalize.Changes.PutTranslation
      require_atomic? false
    end

    update :remove_translation do
      argument :locale, :string, allow_nil?: false
      change AshLocalize.Changes.RemoveTranslation
      require_atomic? false
    end

    # A site that changes its language rebases its records in the same action, so the
    # default locale function already answers the new language.
    update :rebase_translations do
      accept [:site_locale]
      argument :from, :string, allow_nil?: false
      change AshLocalize.Changes.RebaseTranslations
      require_atomic? false
    end
  end

  def site_locale(%{site_locale: locale}) do
    locale
  end

  def site_locale(nil) do
    nil
  end

  # A site with no language of its own lists no locales, and the German site lists one
  # that is not valid, which is skipped.
  def site_locales(changeset) do
    case Ash.Changeset.get_attribute(changeset, :site_locale) do
      nil -> nil
      "de" -> [:de, :en, "not a locale"]
      _other -> [:en, :fr]
    end
  end
end
