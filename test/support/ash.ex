defmodule Gizzard.TestApp.Domain do
  @moduledoc false
  use Ash.Domain

  resources do
    resource Gizzard.TestApp.Person
    resource Gizzard.TestApp.Note
    resource Gizzard.TestApp.Ticket
    resource Gizzard.TestApp.Comment
    resource Gizzard.TestApp.Purchase
    resource Gizzard.TestApp.Employee
  end
end

# The Ash side of the forms suite, shaped like the Ecto `Checkout`: an embedded address and a list of embedded
# lines, each with a field that must never reach a browser.
defmodule Gizzard.TestApp.PurchaseAddress do
  @moduledoc false
  use Ash.Resource, data_layer: :embedded

  actions do
    defaults [:read, :destroy, create: [:city, :internal], update: [:city]]
  end

  attributes do
    attribute :city, :string, public?: true, allow_nil?: false
    attribute :internal, :string
  end
end

# A list inside a row of a list.
defmodule Gizzard.TestApp.PurchasePart do
  @moduledoc false
  use Ash.Resource, data_layer: :embedded

  actions do
    defaults [:read, :destroy, create: [:label], update: [:label]]
  end

  attributes do
    uuid_primary_key :id, default: &Ecto.UUID.generate/0, public?: true
    attribute :label, :string, public?: true, allow_nil?: false
  end
end

defmodule Gizzard.TestApp.PurchaseLine do
  @moduledoc false
  use Ash.Resource, data_layer: :embedded

  actions do
    defaults [:read, :destroy]

    create :create do
      primary? true
      accept [:name, :qty, :parts, :internal]
      argument :pin, :string, sensitive?: true
    end

    update :update do
      primary? true
      accept [:name, :qty, :parts]
      argument :pin, :string, sensitive?: true
    end
  end

  attributes do
    uuid_primary_key :id, default: &Ecto.UUID.generate/0, public?: true
    attribute :name, :string, public?: true, allow_nil?: false
    attribute :qty, :integer, public?: true, constraints: [min: 1]
    attribute :parts, {:array, Gizzard.TestApp.PurchasePart}, public?: true, default: []
    attribute :internal, :string
  end
end

# The members of a union, which AshPhoenix nests as a form with a hidden `_union_type`.
defmodule Gizzard.TestApp.Card do
  @moduledoc false
  use Ash.Resource, data_layer: :embedded

  actions do
    defaults [:read, :destroy, create: [:kind, :message, :internal], update: [:message]]
  end

  attributes do
    attribute :kind, :atom, public?: true, default: :card
    attribute :message, :string, public?: true
    attribute :internal, :string
  end
end

defmodule Gizzard.TestApp.Voucher do
  @moduledoc false
  use Ash.Resource, data_layer: :embedded

  actions do
    defaults [:read, :destroy, create: [:kind, :amount], update: [:amount]]
  end

  attributes do
    attribute :kind, :atom, public?: true, default: :voucher
    attribute :amount, :integer, public?: true
  end
end

defmodule Gizzard.TestApp.Purchase do
  @moduledoc false
  use Ash.Resource, domain: Gizzard.TestApp.Domain, data_layer: Ash.DataLayer.Ets

  @fields [:email, :note, :count, :due, :express, :size, :country, :tags, :address, :lines, :gift]

  actions do
    defaults [:read]

    create :create do
      primary? true
      accept @fields ++ [:password_hash, :internal]
      argument :password, :string, sensitive?: true
    end

    update :update do
      primary? true
      accept @fields
      argument :password, :string, sensitive?: true
      require_atomic? false
    end
  end

  validations do
    validate match(:email, "@"), message: "must have an @"
  end

  attributes do
    uuid_primary_key :id, default: &Ecto.UUID.generate/0
    attribute :email, :string, public?: true, allow_nil?: false
    attribute :note, :string, public?: true
    attribute :count, :integer, public?: true, constraints: [min: 1]
    attribute :due, :date, public?: true
    attribute :express, :boolean, public?: true, default: false
    attribute :size, :string, public?: true
    attribute :country, :string, public?: true
    attribute :tags, {:array, :string}, public?: true, default: []
    attribute :password_hash, :string, sensitive?: true
    attribute :internal, :string
    attribute :address, Gizzard.TestApp.PurchaseAddress, public?: true
    attribute :lines, {:array, Gizzard.TestApp.PurchaseLine}, public?: true, default: []

    attribute :gift, :union,
      public?: true,
      constraints: [
        types: [
          card: [type: Gizzard.TestApp.Card, tag: :kind, tag_value: :card],
          voucher: [type: Gizzard.TestApp.Voucher, tag: :kind, tag_value: :voucher]
        ]
      ]
  end
end

# `street` is under a field policy of the embedded resource itself. Ash keeps the forbidden value in
# `%Ash.ForbiddenField{original_value: _}` there, so that it can write the record back.
defmodule Gizzard.TestApp.Address do
  @moduledoc false
  use Ash.Resource, data_layer: :embedded, authorizers: [Ash.Policy.Authorizer]

  actions do
    defaults [:read, create: [:city, :street, :door_code], update: [:city, :street]]
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end

  field_policies do
    field_policy :street do
      authorize_if actor_attribute_equals(:role, :admin)
    end

    field_policy :* do
      authorize_if always()
    end
  end

  attributes do
    attribute :city, :string, public?: true, allow_nil?: false
    attribute :street, :string, public?: true
    attribute :door_code, :string
  end
end

# A place of an employee's, as a single nested form and as a row. Only an admin may see whether it has an alarm.
defmodule Gizzard.TestApp.Site do
  @moduledoc false
  use Ash.Resource, data_layer: :embedded, authorizers: [Ash.Policy.Authorizer]

  actions do
    defaults [:read, :destroy, create: [:name, :alarm], update: [:name, :alarm]]
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end

  field_policies do
    field_policy :alarm do
      authorize_if actor_attribute_equals(:role, :admin)
    end

    field_policy :* do
      authorize_if always()
    end
  end

  attributes do
    uuid_primary_key :id, default: &Ecto.UUID.generate/0, public?: true
    attribute :name, :string, public?: true
    attribute :alarm, :boolean, public?: true
  end
end

# Anyone may change an employee, and only an admin may see more than the name, the office and the desks. There is a
# field for each kind of control, a nested form and a list of them.
defmodule Gizzard.TestApp.Employee do
  @moduledoc false
  use Ash.Resource,
    domain: Gizzard.TestApp.Domain,
    data_layer: Ash.DataLayer.Ets,
    authorizers: [Ash.Policy.Authorizer]

  @hidden [:salary, :motto, :level, :remote, :badges, :home, :cabins]
  @fields [:name, :office, :desks] ++ @hidden

  actions do
    defaults [:read, create: @fields]

    update :update do
      primary? true
      accept @fields
      require_atomic? false
    end
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end

  field_policies do
    field_policy @hidden do
      authorize_if actor_attribute_equals(:role, :admin)
    end

    field_policy :* do
      authorize_if always()
    end
  end

  attributes do
    uuid_primary_key :id, default: &Ecto.UUID.generate/0
    attribute :name, :string, public?: true, allow_nil?: false
    attribute :salary, :string, public?: true
    # An empty text is a value of its own here, and not `nil`.
    attribute :motto, :string, public?: true, constraints: [allow_empty?: true]
    attribute :level, :string, public?: true
    attribute :remote, :boolean, public?: true
    attribute :badges, {:array, :string}, public?: true
    attribute :office, Gizzard.TestApp.Site, public?: true
    attribute :desks, {:array, Gizzard.TestApp.Site}, public?: true
    attribute :home, Gizzard.TestApp.Site, public?: true
    attribute :cabins, {:array, Gizzard.TestApp.Site}, public?: true
  end
end

# A resource that holds itself, which has no finite type when used bare.
defmodule Gizzard.TestApp.Tree do
  @moduledoc false
  use Ash.Resource, data_layer: :embedded

  attributes do
    attribute :name, :string, public?: true

    attribute :children, {:array, :struct},
      public?: true,
      constraints: [items: [instance_of: __MODULE__]]
  end
end

defmodule Gizzard.TestApp.Mood do
  @moduledoc false
  use Ash.Type.Enum, values: [:happy, :sad]
end

defmodule Gizzard.TestApp.Note do
  @moduledoc false
  use Ash.Resource, domain: Gizzard.TestApp.Domain, data_layer: Ash.DataLayer.Ets

  actions do
    defaults [
      :read,
      :destroy,
      create: [:text, :person_id, :tag, :mood, :attachment, :position],
      update: [:text]
    ]

    # For a single nested form of a relationship.
    update :rewrite_person do
      argument :person, :map
      change manage_relationship(:person, type: :direct_control)
      require_atomic? false
    end

    # For a nested form of a union's member, whose field policy hides a field.
    update :attach do
      accept [:attachment]
      require_atomic? false
    end
  end

  attributes do
    uuid_primary_key :id, default: &Ecto.UUID.generate/0
    attribute :text, :string, public?: true, allow_nil?: false
    attribute :internal, :string, default: "SECRET-note-internal"
    attribute :tag, :ci_string, public?: true
    attribute :mood, Gizzard.TestApp.Mood, public?: true

    attribute :attachment, :union,
      public?: true,
      constraints: [
        types: [
          place: [type: Gizzard.TestApp.Address],
          count: [type: :integer]
        ]
      ]

    attribute :position, :map,
      public?: true,
      constraints: [fields: [line: [type: :integer, allow_nil?: false], label: [type: :string]]]
  end

  relationships do
    belongs_to :person, Gizzard.TestApp.Person, public?: true, attribute_public?: false
  end

  calculations do
    calculate :shout, :string, expr(text <> "!"), public?: true
  end
end

defmodule Gizzard.TestApp.Status do
  @moduledoc false
  use Ash.Type.Enum, values: ["open", "closed"]
end

# Only an admin may read a comment. The read of a ticket survives that: see `allow_forbidden_field?` below.
defmodule Gizzard.TestApp.Comment do
  @moduledoc false
  use Ash.Resource,
    domain: Gizzard.TestApp.Domain,
    data_layer: Ash.DataLayer.Ets,
    authorizers: [Ash.Policy.Authorizer]

  actions do
    defaults [
      :read,
      :destroy,
      create: [:text, :ticket_id, :attachment, :mood],
      update: [:text]
    ]
  end

  policies do
    policy always() do
      access_type :strict
      authorize_if actor_attribute_equals(:role, :admin)
    end
  end

  attributes do
    uuid_primary_key :id, default: &Ecto.UUID.generate/0
    attribute :text, :string, public?: true
    attribute :mood, :atom, public?: true, constraints: [one_of: [:happy, :sad]]

    attribute :attachment, :union,
      public?: true,
      constraints: [types: [link: [type: :string], count: [type: :integer]]]
  end

  relationships do
    belongs_to :ticket, Gizzard.TestApp.Ticket, public?: true, attribute_public?: false
  end
end

# What Ash allows and an ordinary resource seldom has.
defmodule Gizzard.TestApp.Ticket do
  @moduledoc false
  use Ash.Resource, domain: Gizzard.TestApp.Domain, data_layer: Ash.DataLayer.Ets

  actions do
    defaults [:read, create: [:title, :internal, :status, :labels]]

    # For a nested form of a relationship that the actor may not see.
    update :rewrite_comments do
      argument :comments, {:array, :map}
      change manage_relationship(:comments, type: :direct_control)
      require_atomic? false
    end
  end

  attributes do
    uuid_primary_key :id, default: &Ecto.UUID.generate/0
    attribute :title, :string, public?: true
    # Private and not `sensitive?`, so Ash's `inspect` prints it.
    attribute :internal, :string
    attribute :status, Gizzard.TestApp.Status, public?: true
    attribute :labels, {:array, :string}, public?: true, constraints: [nil_items?: true]
  end

  relationships do
    has_many :comments, Gizzard.TestApp.Comment, public?: true, allow_forbidden_field?: true
  end

  calculations do
    # Ash gives these no key in the struct: the value is in `record.calculations`.
    calculate :score, :integer, expr(1), public?: true, field?: false
    calculate :private_score, :integer, expr(2), field?: false
  end

  aggregates do
    first :latest, :comments, :attachment, public?: true
    first :mood, :comments, :mood, public?: true
    list :moods, :comments, :mood, public?: true
    list :all_moods, :comments, :mood, public?: true, include_nil?: true

    # The ETS data layer cannot load it. The tests put its value in the struct.
    custom :texts, :comments, :string do
      public? true
      implementation {Gizzard.TestApp.JoinTexts, []}
    end
  end
end

defmodule Gizzard.TestApp.JoinTexts do
  @moduledoc false
  use Ash.Resource.Aggregate.CustomAggregate
end

# `salary` is under a field policy: only an admin may see it.
defmodule Gizzard.TestApp.Person do
  @moduledoc false
  use Ash.Resource,
    domain: Gizzard.TestApp.Domain,
    data_layer: Ash.DataLayer.Ets,
    authorizers: [Ash.Policy.Authorizer]

  actions do
    defaults [:destroy, create: [:name, :salary, :address, :internal_note], update: [:name]]

    # For nested forms of a relationship, which a form test leaves unloaded. The argument of the second has
    # another name than the relationship, and the third only ever adds.
    update :rewrite_notes do
      argument :notes, {:array, :map}
      change manage_relationship(:notes, type: :direct_control)
      require_atomic? false
    end

    update :rewrite_entries do
      argument :entries, {:array, :map}
      change manage_relationship(:entries, :notes, type: :direct_control)
      require_atomic? false
    end

    update :add_notes do
      argument :notes, {:array, :map}
      change manage_relationship(:notes, type: :create)
      require_atomic? false
    end

    # Takes the ids of notes, which one control holds.
    update :tag_notes do
      argument :notes, {:array, :string}
      require_atomic? false
    end

    create :create_with_notes do
      accept [:name]
      argument :notes, {:array, :map}
      change manage_relationship(:notes, type: :direct_control)
    end

    read :read do
      primary? true
      pagination offset?: true, keyset?: true, required?: false, countable: true
    end
  end

  policies do
    policy always() do
      authorize_if always()
    end
  end

  field_policies do
    field_policy :salary do
      authorize_if actor_attribute_equals(:role, :admin)
    end

    field_policy :* do
      authorize_if always()
    end
  end

  attributes do
    uuid_primary_key :id, default: &Ecto.UUID.generate/0
    attribute :name, :string, public?: true, allow_nil?: false
    attribute :salary, :string, public?: true
    attribute :address, Gizzard.TestApp.Address, public?: true
    attribute :internal_note, :string
  end

  relationships do
    has_many :notes, Gizzard.TestApp.Note, public?: true
  end

  calculations do
    calculate :greeting, :string, expr("Hi " <> name), public?: true
    calculate :private_greeting, :string, expr("Psst " <> name)
  end

  aggregates do
    count :note_count, :notes, public?: true
  end
end
