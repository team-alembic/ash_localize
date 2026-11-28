defmodule AshLocalize.Test.PgMedia do
  @moduledoc false
  use Ash.Resource,
    domain: AshLocalize.Test.Domain,
    data_layer: AshPostgres.DataLayer,
    extensions: [AshLocalize.Translations]

  postgres do
    table "pg_media"
    repo(AshLocalize.Test.Repo)
  end

  translations do
    translates [:name, :description]
    default_locale :en
    locales [:en, :es, :fr]
  end

  attributes do
    uuid_primary_key :id
    attribute :name, :string, public?: true, constraints: [max_length: 20]
    attribute :description, :string, public?: true
  end

  actions do
    defaults [:read, :destroy, create: [:name, :description, :translations]]

    update :put_translation do
      argument :locale, :string, allow_nil?: false
      argument :translation, :map, allow_nil?: false
      change AshLocalize.Changes.PutTranslation
    end

    update :remove_translation do
      argument :locale, :string, allow_nil?: false
      change AshLocalize.Changes.RemoveTranslation
    end

    update :rebase_translations do
      argument :from, :string, allow_nil?: false
      change AshLocalize.Changes.RebaseTranslations
      require_atomic? false
    end
  end
end
