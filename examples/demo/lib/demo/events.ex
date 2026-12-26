# region: resources
defmodule Demo.Events do
  @moduledoc "The Ash domain of the example, kept in memory."
  use Ash.Domain, validate_config_inclusion?: false

  resources do
    resource(Demo.Events.Rsvp)
  end
end

defmodule Demo.Events.Guest do
  @moduledoc "A guest of an RSVP."
  use Ash.Resource, data_layer: :embedded

  attributes do
    attribute(:name, :string, public?: true, allow_nil?: false)
  end
end

defmodule Demo.Events.Rsvp do
  @moduledoc "An RSVP, with its guests."
  use Ash.Resource, domain: Demo.Events, data_layer: Ash.DataLayer.Ets

  actions do
    create :create do
      accept([:email, :guests])
      argument(:password, :string, sensitive?: true)
    end
  end

  attributes do
    uuid_primary_key(:id)
    attribute(:email, :string, public?: true, allow_nil?: false)
    attribute(:guests, {:array, Demo.Events.Guest}, public?: true, default: [])
  end
end

# endregion
