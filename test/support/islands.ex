defmodule Gizzard.TestApp.Islands do
  @moduledoc false
  use Gizzard

  @user %{id: :integer, name: :string, address: %{city: :string, zip: {:nullable, :string}}}
  @row %{id: :string, name: :string, qty: :integer, tags: {:list, :string}}

  @doc "Shows every prop twice: as JSON, and as ordinary DOM."
  attr :currency, :string, required: true
  attr :count, :integer, required: true
  attr :ratio, :float, required: true
  attr :flag, :boolean, required: true
  attr :mode, :atom, required: true
  attr :note, {:nullable, :string}, required: true
  attr :user, {:nullable, @user}, required: true
  attr :items, {:list, @row}, required: true
  attr :open_items, {:list, %{id: :string, name: :string}}, required: true
  attr :title, :string, required: true
  attr :tags, {:list, :string}, required: true
  solid :probe

  attr :items, {:list, @row}, required: true
  solid :rows

  # Rows identified by a field other than `id`.
  attr :items, {:list, %{code: :string, name: :string, qty: :integer}}, key: :code, required: true
  solid :coded_rows, from: "Rows.tsx"

  attr :label, :string, required: true
  attr :count, :integer, required: true
  solid :counter

  attr :count, :integer, required: true
  attr :fail_at, :integer, required: true
  solid :boom_render

  attr :count, :integer, required: true
  solid :boom_effect

  attr :label, :string, required: true
  solid :slow

  # A bare resource, a field list and a page, all read through Ash.
  attr :person, Gizzard.TestApp.Person, required: true

  attr :people, {:list, {Gizzard.TestApp.Person, [:name, :salary, :greeting, :note_count]}},
    required: true

  attr :page, {:page, {Gizzard.TestApp.Person, [:name, address: [:city, :street]]}},
    required: true

  solid :person_card

  attr :count, :integer, required: true
  event :bump, %{}, reply: %{count: :integer}
  push :bumped, %{count: :integer}
  solid :order

  # One island with an event that is replied to, one that may be left out, a push and a JS command.
  attr :qty, :integer, required: true
  attr :toggle, Phoenix.LiveView.JS
  event :set_qty, %{qty: :integer}, reply: %{qty: :integer}
  event :note, %{text: :string, on: {:nullable, Date}}, required: false
  push :highlight, %{note: :string}
  solid :panel

  attr :todos, {:list, %{id: :string, title: :string}}, required: true
  event :add, %{id: :string, title: :string}
  event :remove, %{id: :string}
  solid :todos

  attr :tab, :string, required: true
  solid :nav_bar

  attr :links, {:list, %{id: :string, kind: :string, to: :string}}, required: true
  solid :links

  attr :items, {:async, {:list, :string}}, required: true
  solid :async_list

  attr :lines, {:stream, %{id: :string, text: :string}}, required: true
  attr :v, :integer, default: 0
  solid :feed

  # Places the default slot and two named ones.
  attr :title, :string, required: true
  slot :inner_block
  slot :header
  slot :footer
  solid :card

  # Places its slot outside the host, in a Solid `<Portal>`.
  slot :inner_block
  solid :dialog

  # Reads data that it fetches itself.
  attr :label, :string, required: true
  attr :nested, :boolean, default: false
  solid :fetched

  # Renders a part that is a chunk of its own, through Solid's `lazy`, with the slot inside it.
  attr :note, :string, required: true
  slot :inner_block
  solid :lazy_note

  # Fails in the way that `fail` names, or takes long, while the server renders it.
  attr :count, :integer, required: true
  attr :fail, :string, default: "no"
  attr :ms, :integer, default: 0
  solid :server_only

  # Rows with no field that identifies them.
  attr :items, {:list, %{name: :string, qty: :integer}}, required: true
  solid :keyless_rows, from: "Rows.tsx"

  # The same fields for the Ecto `Checkout` and the Ash `Purchase` of the forms suite.
  @checkout %{
    email: :string,
    note: :string,
    count: :integer,
    due: Date,
    express: :boolean,
    size: :string,
    country: :string,
    tags: {:list, :string},
    password: {:write_only, :string},
    address: %{city: :string},
    lines:
      {:list,
       %{
         name: :string,
         qty: :integer,
         pin: {:write_only, :string},
         parts: {:list, %{label: :string}}
       }}
  }

  @doc "A checkout form with every kind of control, nested forms and two uploads."
  attr :form, {:form, @checkout}, required: true
  attr :photos, :upload, required: true
  attr :docs, :upload, required: true
  event :cancel_upload, %{upload: :string, ref: :string}
  solid :checkout

  @doc "The same form, with controls that are no native ones."
  attr :form, {:form, @checkout}, required: true
  solid :custom_checkout

  @doc "One field of a HEEx form, which holds a text."
  attr :name, :string, required: true
  attr :value, :string
  attr :label, :string, required: true
  attr :options, {:list, :string}, required: true
  solid :picker

  @doc "One field of a HEEx form, which holds a list."
  attr :name, :string, required: true
  attr :value, {:list, :string}, required: true
  attr :options, {:list, :string}, required: true
  solid :tag_picker

  @doc "A small form with an upload, of which a page holds several."
  attr :form,
       {:form,
        %{
          email: :string,
          password: {:write_only, :string},
          lines: {:list, %{name: :string}}
        }},
       required: true

  attr :photos, :upload, required: true
  solid :contact

  @site %{name: :string, alarm: :boolean}

  @doc "A form of an employee, of whom not everyone may see everything."
  attr :form,
       {:form,
        %{
          name: :string,
          salary: :string,
          motto: :string,
          level: :string,
          remote: :boolean,
          badges: {:list, :string},
          office: @site,
          desks: {:list, @site},
          home: @site,
          cabins: {:list, @site}
        }},
       required: true

  solid :staff
end
