defmodule AshLocalize.Test.TenantMedia do
  @moduledoc false

  # Each site chooses its default locale and its locales, read from the tenant.
  use Ash.Resource,
    domain: AshLocalize.Test.Domain,
    data_layer: AshPostgres.DataLayer,
    extensions: [AshLocalize.Translations]

  postgres do
    table "pg_tenant_media"
    repo(AshLocalize.Test.Repo)
  end

  multitenancy do
    strategy :attribute
    attribute :site_id
  end

  translations do
    translates [:name]
    default_locale {AshLocalize.Test.Sites, :default_locale, []}
    locales {AshLocalize.Test.Sites, :locales, []}
    tenants {AshLocalize.Test.Sites, :tenants, []}
  end

  attributes do
    uuid_primary_key :id
    attribute :site_id, :string, allow_nil?: false, public?: true
    attribute :name, :string, public?: true
  end

  actions do
    defaults [:read, create: [:name, :translations], update: [:translations]]

    # Every site's rows at once, as an administrator's listing reads them.
    read :every_site do
      multitenancy :bypass
    end

    update :put_translation do
      argument :locale, :string, allow_nil?: false
      argument :translation, :map, allow_nil?: false
      change AshLocalize.Changes.PutTranslation
      require_atomic? false
    end

    update :remove_translation do
      argument :locale, :string, allow_nil?: false
      change AshLocalize.Changes.RemoveTranslation
    end
  end
end
