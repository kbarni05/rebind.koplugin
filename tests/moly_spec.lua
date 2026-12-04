local Cover = require("rebind/cover")
local Http = require("rebind/http")
local Images = require("tests/support/images")
local Lookup = require("rebind/lookup")
local Moly = require("rebind/providers/moly")
local FakeTransport = require("tests/support/fake_transport")

local T = {}

local ISBN_13 = "9789631438413"
local ISBN_10 = "9637519416"

local function setup(routes, opts)
    local transport = FakeTransport.new(routes, "moly")
    local sleeps = {}
    local now = 1000
    local http = Http.new{
        transport = transport:fn(),
        sleep = function(seconds)
            sleeps[#sleeps + 1] = seconds
            now = now + seconds
        end,
        version = "2.1.0",
    }
    local provider_opts = {
        min_interval = 0,
        clock = function()
            return now
        end,
    }
    for k, v in pairs(opts or {}) do
        provider_opts[k] = v
    end
    local function advance(seconds)
        now = now + seconds
    end
    return Moly.new(http, provider_opts), transport, sleeps, advance, http
end

local function lookup(provider, meta)
    return Lookup.find({ provider }, meta)
end

T["an isbn-13 lookup returns the matching hungarian edition with full metadata"] = function(a)
    local provider, transport = setup({ { when = "q=" .. ISBN_13, file = "isbn_elet.json" } })
    local result = lookup(provider, { isbn_13 = ISBN_13, title = "Élet" })
    a.eq(result.method, "isbn")
    a.eq(result.provider.id, "moly")
    a.eq(#result.matches, 1)
    local match = result.matches[1]
    a.eq(match.provider_id, "moly")
    a.eq(match.provider_name, "Moly.hu")
    a.eq(match.is_edition, true)
    a.eq(match.by_isbn, true)
    a.eq(match.edition_id, "401908:1")
    a.eq(match.title, "Élet")
    a.eq(match.authors[1], "Karl Ove Knausgård")
    a.eq(match.publisher, "Magvető")
    a.eq(match.isbn, ISBN_13)
    a.eq(match.language, "hu")
    a.eq(match.first_published, "2019")
    a.eq(match.release_year, "2019")
    a.eq(match.series, "Harcom")
    a.eq(match.series_index, 4)
    a.eq(match.cover.url, "https://assets.moly.hu/system/covers/big/covers_536762.jpg")
    a.contains(match.description, "A Harcom sorozat negyedik része.")
    a.eq(match.description:find("\r", 1, true), nil)
    a.eq(table.concat(match.genres, "|"), "autofikció|kortárs|norvég szerző|regény")
    a.eq(#transport.calls, 1)
end

T["an isbn-10 lookup normalizes the isbn to isbn-13"] = function(a)
    local provider = setup({ { when = "q=" .. ISBN_10, file = "isbn_magus.json" } })
    local result = lookup(provider, { isbn_10 = ISBN_10 })
    a.eq(result.method, "isbn")
    local match = result.matches[1]
    a.eq(match.title, "Az érzőszívű mágus")
    a.eq(match.isbn, "9789637519413")
    a.eq(match.series, "A Résháború")
    a.eq(match.series_index, 1)
    a.eq(match.first_published, "1991")
    a.eq(match.publisher, "Unikornis")
end

T["an unknown isbn falls back to title and author search"] = function(a)
    local provider, transport = setup({
        { when = "q=" .. ISBN_13, file = "search_none.json" },
        { when = "q=Szabó Magda Az ajtó", file = "search_az_ajto.json" },
    })
    local result = lookup(provider, { isbn_13 = ISBN_13, title = "Az ajtó", authors = { "Szabó Magda" } })
    a.eq(result.method, "search")
    a.eq(#result.matches, 2)
    a.eq(result.matches[1].title, "Az ajtó")
    a.eq(result.matches[1].authors[1], "Szabó Magda")
    a.eq(#transport.calls, 2)
end

T["accented hungarian search ranks exact title and author first even in western name order"] = function(a)
    local provider, transport = setup({
        { when = "q=Magda Szabó Az ajtó", file = "search_az_ajto.json" },
    })
    local result = lookup(provider, { title = "Az ajtó", authors = { "Magda Szabó" } })
    a.eq(result.method, "search")
    local match = result.matches[1]
    a.eq(match.title, "Az ajtó")
    a.eq(match.authors[1], "Szabó Magda")
    a.eq(match.has_editions, true)
    a.eq(match.is_edition, false)
    a.eq(match.first_published, "1987")
    a.eq(match.release_year, "2022")
    a.eq(match.publisher, "Jaffa, Magvető")
    a.eq(match.cover.url, "https://assets.moly.hu/system/covers/big/covers_712345.jpg")
    a.contains(transport.calls[1].url, "%C3%B3")
    a.eq(#transport.calls, 1)
end

T["when author and title only find english books, title search is merged and hungarian comes first"] = function(a)
    local provider, transport = setup({
        { when = "q=Frank Herbert Dűne", file = "search_dune_en.json" },
        { when = "q=Dűne", file = "search_dune_hu.json" },
    })
    local result = lookup(provider, { title = "Dűne", authors = { "Frank Herbert" } })
    a.eq(result.method, "search")
    a.eq(#result.matches, 2)
    a.eq(result.matches[1].title, "A Dűne")
    a.eq(result.matches[1].language, "hu")
    a.eq(result.matches[1].publisher, "GABO")
    a.eq(result.matches[2].language, "en")
    a.eq(#transport.calls, 2)
end

T["multiple authors separated by hyphen or en dash are split cleanly"] = function(a)
    local body = [[{"id":1,"author":"Gárdonyi Géza - Nógrádi Gergely – Szabó Károly","title":"Egri csillagok","languages":["magyar"]}]]
    local provider = setup({ { when = "q=Egri csillagok", body = "[" .. body .. "]" } })
    local result = lookup(provider, { title = "Egri csillagok" })
    a.eq(table.concat(result.matches[1].authors, "|"), "Gárdonyi Géza|Nógrádi Gergely|Szabó Károly")
end

T["editions and pick_edition use parsed parallel arrays with no extra network calls"] = function(a)
    local provider, transport = setup({
        { when = "q=Szabó Magda Az ajtó", file = "search_az_ajto.json" },
    })
    local match = lookup(provider, { title = "Az ajtó", authors = { "Szabó Magda" } }).matches[1]
    local editions, truncated = provider:editions(match, "hu")
    a.eq(truncated, false)
    a.eq(#editions, 3)
    a.eq(editions[1].release_year, "2022")
    a.eq(editions[1].publisher, "Jaffa, Magvető")
    a.eq(editions[2].release_year, "2004")
    a.eq(editions[2].publisher, "Titis")
    a.eq(editions[3].release_year, "1987")
    a.eq(editions[3].isbn, "9789631411546")

    local picked = provider:pick_edition(match, nil)
    a.eq(picked.is_edition, true)
    a.eq(picked.release_year, "2022")
    a.eq(picked.cover.url, "https://assets.moly.hu/system/covers/big/covers_712345.jpg")
    a.eq(#transport.calls, 1)
end

T["editions and pick_edition return empty when a different language is requested"] = function(a)
    local provider = setup({
        { when = "q=Szabó Magda Az ajtó", file = "search_az_ajto.json" },
    })
    local match = lookup(provider, { title = "Az ajtó", authors = { "Szabó Magda" } }).matches[1]
    local editions = provider:editions(match, "de")
    a.eq(#editions, 0)
    a.eq(provider:pick_edition(match, "de"), nil)
    a.eq(provider:pick_edition(match, "not a language"), nil)
end

T["repeated queries hit the in-memory cache until ttl expires"] = function(a)
    local provider, transport, _sleeps, advance = setup({
        { when = "q=" .. ISBN_13, file = "isbn_elet.json" },
    })
    local first = lookup(provider, { isbn_13 = ISBN_13 })
    local second = lookup(provider, { isbn_13 = ISBN_13 })
    a.eq(first.matches[1].title, "Élet")
    a.eq(second.matches[1].title, "Élet")
    a.eq(#transport.calls, 1)

    advance(601)
    lookup(provider, { isbn_13 = ISBN_13 })
    a.eq(#transport.calls, 2)
end

T["rate limiting sleeps when consecutive requests happen faster than min_interval"] = function(a)
    local provider, transport, sleeps, advance = setup({
        { when = "q=Egri csillagok", file = "search_none.json" },
        { when = "q=Az ajtó", file = "search_az_ajto.json" },
    }, { min_interval = 0.5 })
    lookup(provider, { title = "Egri csillagok" })
    advance(0.1)
    lookup(provider, { title = "Az ajtó" })
    a.eq(#transport.calls, 2)
    a.eq(#sleeps, 1)
    a.is_true(math.abs(sleeps[1] - 0.4) < 0.001, "expected sleep of 0.4s")
end

T["http 429 is retried and http errors or invalid json are handled gracefully"] = function(a)
    local provider, transport, sleeps = setup({
        { when = "q=" .. ISBN_13, responses = {
            { status = 429, headers = { ["retry-after"] = "2" } },
            { file = "isbn_elet.json" },
        } },
        { when = "q=Broken", status = 503 },
        { when = "q=BadJson", body = "<html>error</html>" },
    })
    local ok_res = lookup(provider, { isbn_13 = ISBN_13 })
    a.eq(ok_res.matches[1].title, "Élet")
    a.eq(sleeps[1], 2)

    local err_res = lookup(provider, { title = "Broken" })
    a.eq(#err_res.matches, 0)
    a.eq(err_res.skipped[1].provider.id, "moly")
    a.eq(err_res.skipped[1].failed, true)

    local bad_res = lookup(provider, { title = "BadJson" })
    a.eq(#bad_res.matches, 0)
    a.eq(bad_res.skipped[1].failed, true)
    a.eq(#transport.calls, 4)
end

T["cover attachment fetches the moly cover image"] = function(a)
    local jpeg = Images.jpeg(400, 600)
    local provider, _transport, _sleeps, _advance, http = setup({
        { when = "q=" .. ISBN_13, file = "isbn_elet.json" },
        { when = "covers_536762.jpg", body = jpeg },
    })
    local match = lookup(provider, { isbn_13 = ISBN_13 }).matches[1]
    local attached = Cover.attach(http, match)
    a.eq(attached.cover_image.width, 400)
    a.eq(attached.cover_image.height, 600)
    a.eq(attached.cover_image.url, "https://assets.moly.hu/system/covers/big/covers_536762.jpg")
end

return T
