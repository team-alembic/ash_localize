defmodule AshLocalize.Test.Domain do
  @moduledoc false
  # Test-support domain hosting the resources that exercise ash_localize end to end.

  use Ash.Domain, validate_config_inclusion?: false

  resources do
    # The translations tests also declare resources inline.
    allow_unregistered? true

    resource AshLocalize.Test.Profile
    resource AshLocalize.Test.Word
    resource AshLocalize.Test.EtsWord
    resource AshLocalize.Test.Media
    resource AshLocalize.Test.ActorLocaleMedia
    resource AshLocalize.Test.ExtendedMedia
    resource AshLocalize.Test.ExtendedMediaReversed
    resource AshLocalize.Test.Category
    resource AshLocalize.Test.SiteMedia
    resource AshLocalize.Test.TenantMedia
    resource AshLocalize.Test.TypedItem
    resource AshLocalize.Test.UnlistedDefaultMedia
    resource AshLocalize.Test.PgMedia
    resource AshLocalize.Test.PgTypedItem
    resource AshLocalize.Test.TranslatedForeignKey
  end
end
