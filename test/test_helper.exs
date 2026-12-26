{:ok, _} = Gizzard.TestApp.start(server: false)

# The tests that install Gizzard into a generated application need the network and minutes. `mix test.install` runs
# them.
ExUnit.start(exclude: [:install])
