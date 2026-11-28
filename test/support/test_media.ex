defmodule AshLocalize.Test.Media do
  @moduledoc false
  use Ash.Resource,
    domain: AshLocalize.Test.Domain,
    data_layer: Ash.DataLayer.Ets,
    extensions: [AshLocalize.Translations]

  translations do
    translates [:name, :description]
    default_locale :en
    locales [:en, :es, :fr]
  end

  # A table per test process, so tests running at once do not see each other's rows.
  ets do
    private? true
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, public?: true, constraints: [max_length: 20]
    attribute :description, :string, public?: true
  end

  relationships do
    belongs_to :category, AshLocalize.Test.Category, public?: true
  end

  actions do
    defaults [:read, create: [:name, :description, :translations, :category_id]]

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

    update :rebase_translations do
      argument :from, :string, allow_nil?: false
      change AshLocalize.Changes.RebaseTranslations
      require_atomic? false
    end
  end
end
