defmodule AshLocalize.Test.Sites do
  @moduledoc false

  # Stands in for an application whose sites choose their languages at runtime.
  @sites %{
    "fr-site" => %{default_locale: :fr, locales: [:fr, :en]},
    "en-site" => %{default_locale: :en, locales: [:en, :es]}
  }

  def default_locale(%{site_id: site_id}) do
    get_in(@sites, [site_id, :default_locale])
  end

  def default_locale(nil) do
    nil
  end

  def tenants do
    Map.keys(@sites)
  end

  def locales(%Ash.Changeset{tenant: tenant}) do
    get_in(@sites, [tenant, :locales]) || []
  end
end
