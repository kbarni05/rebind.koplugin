local FakeTransport = require("tests/support/fake_transport")
local Http = require("rebind/http")
local Updater = require("rebind/updater")

local T = {}

local function client(routes)
    local transport = FakeTransport.new(routes)
    return Http.new{
        transport = transport:fn(),
        sleep = function() end,
        version = "2.5.0-moly.1",
    }, transport
end

T["version comparison handles semver and moly fork tags"] = function(a)
    a.eq(Updater.is_newer("2.5.0", "v2.5.0-moly.1"), true)
    a.eq(Updater.is_newer("2.5.0-moly.1", "v2.5.0-moly.2"), true)
    a.eq(Updater.is_newer("2.5.0-moly.2", "v2.5.0-moly.10"), true)
    a.eq(Updater.is_newer("2.5.0-moly.2", "v2.6.0"), true)
    a.eq(Updater.is_newer("2.5.0-moly.2", "v2.5.0-moly.2"), false)
    a.eq(Updater.is_newer("2.5.0-moly.2", "v2.5.0-moly.1"), false)
    a.eq(Updater.is_newer("2.6.0", "v2.5.0-moly.9"), false)
end

T["check reports an available update when github has a newer release with a zip asset"] = function(a)
    local body = [[{"tag_name":"v2.5.0-moly.2","name":"v2.5.0-moly.2","body":"Added updater","html_url":"https://github.com/kbarni05/rebind.koplugin/releases/tag/v2.5.0-moly.2","assets":[{"name":"rebind.koplugin.zip","browser_download_url":"https://github.com/kbarni05/rebind.koplugin/releases/download/v2.5.0-moly.2/rebind.koplugin.zip"}]}]]
    local http = client({ { when = "api.github.com/repos/kbarni05/rebind.koplugin/releases/latest", body = body } })
    local info = Updater.check(http, "2.5.0-moly.1")
    a.eq(info.update_available, true)
    a.eq(info.current, "2.5.0-moly.1")
    a.eq(info.latest, "2.5.0-moly.2")
    a.eq(info.notes, "Added updater")
    a.contains(info.download_url, "rebind.koplugin.zip")
end

T["check reports up to date when running the latest version"] = function(a)
    local body = [[{"tag_name":"v2.5.0-moly.2","assets":[{"name":"rebind.koplugin.zip","browser_download_url":"https://github.com/kbarni05/rebind.koplugin/releases/download/v2.5.0-moly.2/rebind.koplugin.zip"}]}]]
    local http = client({ { when = "releases/latest", body = body } })
    local info = Updater.check(http, "2.5.0-moly.2")
    a.eq(info.update_available, false)
    a.eq(info.latest, "2.5.0-moly.2")
end

T["check returns nil and error on network failure"] = function(a)
    local http = client({ { when = "releases/latest", status = 503 } })
    local info, err = Updater.check(http, "2.5.0-moly.1")
    a.eq(info, nil)
    a.contains(err, "503")
end

T["safe_relpath allows plugin files and rejects traversal or unexpected prefixes"] = function(a)
    a.eq(Updater.safe_relpath("rebind.koplugin/main.lua"), "main.lua")
    a.eq(Updater.safe_relpath("rebind.koplugin/rebind/providers/moly.lua"), "rebind/providers/moly.lua")
    a.eq(Updater.safe_relpath("rebind.koplugin/../evil.lua"), nil)
    a.eq(Updater.safe_relpath("../rebind.koplugin/main.lua"), nil)
    a.eq(Updater.safe_relpath("other/main.lua"), nil)
    a.eq(Updater.safe_relpath("rebind.koplugin\\main.lua"), nil)
end

T["extract_memory validates required plugin entrypoints and rejects unsafe archives"] = function(a)
    _G.__TEST_FS = {
        ["rebind.koplugin/main.lua"] = "return {}",
        ["rebind.koplugin/_meta.lua"] = "return { version = '2.5.0-moly.2' }",
    }
    _G.__TEST_ORDER = { "rebind.koplugin/main.lua", "rebind.koplugin/_meta.lua" }
    local files, err = Updater.extract_memory("fake.zip")
    a.eq(err, nil)
    a.eq(files["main.lua"], "return {}")

    _G.__TEST_FS = { ["rebind.koplugin/main.lua"] = "return {}" }
    _G.__TEST_ORDER = { "rebind.koplugin/main.lua" }
    local missing, merr = Updater.extract_memory("fake.zip")
    a.eq(missing, nil)
    a.contains(merr, "missing")

    _G.__TEST_FS = { ["rebind.koplugin/../escape.lua"] = "bad" }
    _G.__TEST_ORDER = { "rebind.koplugin/../escape.lua" }
    local bad, berr = Updater.extract_memory("fake.zip")
    a.eq(bad, nil)
    a.contains(berr, "unsafe")
    _G.__TEST_FS = nil
    _G.__TEST_ORDER = nil
end

return T
