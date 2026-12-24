# Serves the test application for the browser suite. Run with `mix test.server`.
{:ok, _} = Gizzard.TestApp.start(server: true)

# The supervisor is linked to this process, so the script must not return.
Process.sleep(:infinity)
