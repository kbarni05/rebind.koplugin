local Isbn = require("rebind/isbn")
local Translate = require("rebind/translate")

local Provider = {}
Provider.__index = Provider

Provider.id = "moly"
Provider.name = "Moly.hu"
Provider.picks_by_language = false

local DOMAIN = "https://moly.hu"
local API_URL = DOMAIN .. "/api/calibre"
local SEARCH_LIMIT = 5
local GENRE_LIMIT = 8
local GENRE_MAX_LENGTH = 40
local CACHE_LIMIT = 100
local CACHE_TTL = 600
local DEFAULT_MIN_INTERVAL = 0.5

local LANG_MAP = {
    ["magyar"] = "hu",
    ["magyar nyelvű"] = "hu",
    ["angol"] = "en",
    ["angol nyelvű"] = "en",
    ["német"] = "de",
    ["német nyelvű"] = "de",
    ["francia"] = "fr",
    ["francia nyelvű"] = "fr",
    ["olasz"] = "it",
    ["olasz nyelvű"] = "it",
    ["spanyol"] = "es",
    ["spanyol nyelvű"] = "es",
    ["orosz"] = "ru",
    ["orosz nyelvű"] = "ru",
    ["török"] = "tr",
    ["török nyelvű"] = "tr",
    ["görög"] = "el",
    ["görög nyelvű"] = "el",
    ["kínai"] = "zh",
    ["kínai nyelvű"] = "zh",
    ["japán"] = "ja",
    ["japán nyelvű"] = "ja",
    ["lengyel"] = "pl",
    ["lengyel nyelvű"] = "pl",
    ["svéd"] = "sv",
    ["svéd nyelvű"] = "sv",
    ["norvég"] = "no",
    ["norvég nyelvű"] = "no",
    ["finn"] = "fi",
    ["finn nyelvű"] = "fi",
    ["cseh"] = "cs",
    ["cseh nyelvű"] = "cs",
    ["román"] = "ro",
    ["román nyelvű"] = "ro",
    ["szlovák"] = "sk",
    ["szlovák nyelvű"] = "sk",
    ["horvát"] = "hr",
    ["horvát nyelvű"] = "hr",
    ["szerb"] = "sr",
    ["szerb nyelvű"] = "sr",
    ["holland"] = "nl",
    ["holland nyelvű"] = "nl",
    ["portugál"] = "pt",
    ["portugál nyelvű"] = "pt",
    ["dán"] = "da",
    ["dán nyelvű"] = "da",
    ["ukrán"] = "uk",
    ["ukrán nyelvű"] = "uk",
    ["koreai"] = "ko",
    ["koreai nyelvű"] = "ko",
    ["latin"] = "la",
    ["latin nyelvű"] = "la",
}

local EXCLUDED_TAGS = {
    ["ekönyv"] = true,
    ["e-könyv"] = true,
    ["hangoskönyv"] = true,
    ["sorozat része"] = true,
    ["online olvasható"] = true,
    ["ai-borító"] = true,
    ["cd/dvd-melléklettel"] = true,
    ["magyar"] = true,
    ["angol"] = true,
    ["német"] = true,
    ["francia"] = true,
}

local HU_UPPER_TO_LOWER = {
    ["Á"] = "á",
    ["É"] = "é",
    ["Í"] = "í",
    ["Ó"] = "ó",
    ["Ö"] = "ö",
    ["Ő"] = "ő",
    ["Ú"] = "ú",
    ["Ü"] = "ü",
    ["Ű"] = "ű",
}

local function hu_lower(text)
    if type(text) ~= "string" then
        return ""
    end
    local out = text:lower()
    for upper, lower in pairs(HU_UPPER_TO_LOWER) do
        out = out:gsub(upper, lower)
    end
    return out
end

local function trim(text)
    if type(text) ~= "string" then
        return nil
    end
    local cleaned = (text:gsub("^%s+", ""):gsub("%s+$", ""))
    return cleaned ~= "" and cleaned or nil
end

local function utf8_length(text)
    return select(2, text:gsub("[^\128-\191]", ""))
end

local function default_clock()
    local ok, socket = pcall(require, "socket")
    if ok and type(socket) == "table" and type(socket.gettime) == "function" then
        return socket.gettime()
    end
    return os.time()
end

local function year_of(value)
    if type(value) == "number" then
        value = tostring(math.floor(value))
    end
    if type(value) ~= "string" then
        return nil
    end
    return value:match("%f[%d]%d%d%d%d%f[%D]")
end

local function normalize_cover_url(value)
    local url = trim(value)
    if not url then
        return nil
    end
    if url:find("^/") then
        url = DOMAIN .. url
    elseif url:find("^http://assets%.moly%.hu/") or url:find("^http://moly%.hu/") then
        url = url:gsub("^http://", "https://", 1)
    end
    if url:find("^https://") then
        return { url = url }
    end
    return nil
end

local function flatten_strings(value, out)
    out = out or {}
    if type(value) == "table" then
        for _i, item in ipairs(value) do
            flatten_strings(item, out)
        end
    elseif type(value) == "string" or type(value) == "number" then
        local text = trim(tostring(value))
        if text then
            out[#out + 1] = text
        end
    end
    return out
end

local function parse_authors(raw_author)
    local authors, seen = {}, {}
    local function add(name)
        local cleaned = trim(name)
        if cleaned then
            local key = hu_lower(cleaned)
            if not seen[key] then
                seen[key] = true
                authors[#authors + 1] = cleaned
            end
        end
    end

    if type(raw_author) == "table" then
        for _i, item in ipairs(flatten_strings(raw_author)) do
            add(item)
        end
        return authors
    end

    if type(raw_author) ~= "string" then
        return authors
    end

    local normalized = raw_author:gsub(" %– ", "\0"):gsub(" %- ", "\0")
    for part in (normalized .. "\0"):gmatch("([^%z]*)%z") do
        add(part)
    end
    return authors
end

local function clean_description(raw)
    local text = trim(raw.description) or trim(raw.comments)
    if not text then
        return nil
    end
    text = text:gsub("\r\n", "\n"):gsub("\r", "\n")
    return trim(text)
end

local function parse_languages(raw)
    local langs, seen = {}, {}
    local function add_lang(label)
        local code = LANG_MAP[hu_lower(label)]
        if code and not seen[code] then
            seen[code] = true
            langs[#langs + 1] = code
        end
    end

    for _i, lang in ipairs(flatten_strings(raw.languages)) do
        add_lang(lang)
    end
    if #langs == 0 then
        for _i, tag in ipairs(flatten_strings(raw.tags)) do
            add_lang(tag)
        end
    end
    if #langs == 0 then
        langs[1] = "hu"
    end
    return langs
end

local function parse_genres(raw)
    if type(raw.tags) ~= "table" then
        return nil
    end
    local genres, seen = {}, {}
    for _i, tag in ipairs(raw.tags) do
        local cleaned = trim(tag)
        if cleaned then
            local key = hu_lower(cleaned)
            if not EXCLUDED_TAGS[key] and not LANG_MAP[key] and not key:find("nyelvű", 1, true)
                and not seen[key] and utf8_length(cleaned) <= GENRE_MAX_LENGTH then
                seen[key] = true
                genres[#genres + 1] = cleaned
                if #genres >= GENRE_LIMIT then
                    break
                end
            end
        end
    end
    return #genres > 0 and genres or nil
end

local function publisher_of(entry)
    local names, seen = {}, {}
    for _i, name in ipairs(flatten_strings(entry)) do
        local key = hu_lower(name)
        if not seen[key] then
            seen[key] = true
            names[#names + 1] = name
        end
    end
    return #names > 0 and table.concat(names, ", ") or nil
end

local function is_nested_publisher_list(pub)
    if type(pub) ~= "table" then
        return false
    end
    for _i, item in ipairs(pub) do
        if type(item) == "table" then
            return true
        end
    end
    return false
end

local function is_array_edition_record(raw)
    return type(raw.cover) == "table" or type(raw.isbn) == "table"
        or type(raw.pubdate) == "table" or is_nested_publisher_list(raw.publisher)
end

local function table_max_index(t)
    if type(t) ~= "table" then
        return 0
    end
    local max_i = #t
    for k in pairs(t) do
        if type(k) == "number" and k > max_i and k == math.floor(k) then
            max_i = k
        end
    end
    return max_i
end

local function parse_editions(raw)
    if not is_array_edition_record(raw) then
        return {
            {
                index = 1,
                cover = normalize_cover_url(raw.cover),
                isbn = Isbn.to_13(type(raw.isbn) == "string" and raw.isbn or nil),
                release_year = year_of(raw.pubdate),
                publisher = publisher_of(raw.publisher),
            },
        }
    end

    local count = math.max(
        table_max_index(raw.cover),
        table_max_index(raw.isbn),
        table_max_index(raw.pubdate),
        table_max_index(raw.publisher)
    )
    if count == 0 then
        return {}
    end

    local editions, seen = {}, {}
    for i = 1, count do
        local cover = type(raw.cover) == "table" and normalize_cover_url(raw.cover[i]) or nil
        local raw_isbn = type(raw.isbn) == "table" and raw.isbn[i] or nil
        local isbn = type(raw_isbn) == "string" and Isbn.to_13(raw_isbn) or nil
        local year = type(raw.pubdate) == "table" and year_of(raw.pubdate[i]) or nil
        local pub = type(raw.publisher) == "table" and publisher_of(raw.publisher[i]) or nil
        if cover or isbn or year or pub then
            local sig = table.concat({
                pub or "",
                year or "",
                isbn or "",
                cover and cover.url or "",
            }, "\0")
            if not seen[sig] then
                seen[sig] = true
                editions[#editions + 1] = {
                    index = i,
                    cover = cover,
                    isbn = isbn,
                    release_year = year,
                    publisher = pub,
                }
            end
        end
    end
    return editions
end

local function edition_score(ed)
    local score = 0
    if ed.cover then
        score = score + 40000
    end
    if ed.isbn then
        score = score + 20000
    end
    if ed.publisher then
        score = score + 10000
    end
    score = score + (tonumber(ed.release_year) or 0)
    return score
end

local function sort_editions(editions)
    local out = {}
    for i, ed in ipairs(editions) do
        out[i] = ed
    end
    table.sort(out, function(a, b)
        local ya = tonumber(a.release_year) or 0
        local yb = tonumber(b.release_year) or 0
        if ya ~= yb then
            return ya > yb
        end
        local sa, sb = edition_score(a), edition_score(b)
        if sa ~= sb then
            return sa > sb
        end
        return a.index < b.index
    end)
    return out
end

local function best_edition_of(editions)
    local best
    for _i, ed in ipairs(editions) do
        if not best or edition_score(ed) > edition_score(best) then
            best = ed
        end
    end
    return best
end

local function earliest_year(editions)
    local earliest
    for _i, ed in ipairs(editions) do
        local y = tonumber(ed.release_year)
        if y and (not earliest or y < earliest) then
            earliest = y
        end
    end
    return earliest and tostring(earliest) or nil
end

local function language_code(language)
    local code = Translate.normalize(language)
    if code and not code:match("^%a%a%a?$") then
        return false
    end
    return code
end

local function has_language(languages, target)
    for _i, code in ipairs(languages or {}) do
        if code == target then
            return true
        end
    end
    return false
end

local function word_tokens(text)
    local tokens = {}
    local lowered = hu_lower(text)
    for token in lowered:gmatch("[%w\128-\255]+") do
        if #token >= 2 then
            tokens[token] = true
        end
    end
    return tokens
end

local function token_overlap(a, b)
    local ta, tb = word_tokens(a), word_tokens(b)
    local hits, total = 0, 0
    for token in pairs(ta) do
        total = total + 1
        if tb[token] then
            hits = hits + 1
        end
    end
    if total == 0 then
        return 0
    end
    return hits / total
end

local function match_rank(match, meta, requested_lang, original_index)
    local score = 0
    local langs = match.ref and match.ref.languages or { match.language }
    if requested_lang and has_language(langs, requested_lang) then
        score = score + 500
    end
    if has_language(langs, "hu") then
        score = score + 400
    end

    if meta.title and meta.title ~= "" and match.title then
        local wanted = hu_lower(trim(meta.title) or "")
        local candidate = hu_lower(match.title)
        if candidate == wanted then
            score = score + 300
        elseif candidate:sub(1, #wanted) == wanted or wanted:sub(1, #candidate) == candidate then
            score = score + 180
        else
            score = score + math.floor(token_overlap(wanted, candidate) * 150)
        end
    end

    local wanted_author = meta.authors and meta.authors[1]
    if wanted_author and wanted_author ~= "" and type(match.authors) == "table" then
        local best_author = 0
        for _i, name in ipairs(match.authors) do
            local overlap = token_overlap(wanted_author, name)
            if overlap > best_author then
                best_author = overlap
            end
        end
        score = score + math.floor(best_author * 250)
    end

    if match.cover then
        score = score + 20
    end
    if match.description then
        score = score + 10
    end
    return score - original_index * 0.01
end

function Provider.available()
    return true
end

function Provider.new(http, opts)
    opts = opts or {}
    return setmetatable({
        http = http,
        cache = opts.cache or {},
        min_interval = opts.min_interval ~= nil and opts.min_interval or DEFAULT_MIN_INTERVAL,
        clock = opts.clock or default_clock,
        sleep = opts.sleep or (http and http.sleep) or function() end,
        last_request_at = nil,
    }, Provider)
end

function Provider:ready()
    return true
end

function Provider:_throttle()
    if self.min_interval <= 0 then
        return
    end
    local now = self.clock()
    if self.last_request_at then
        local elapsed = now - self.last_request_at
        if elapsed >= 0 and elapsed < self.min_interval then
            self.sleep(self.min_interval - elapsed)
            now = self.clock()
        end
    end
    self.last_request_at = now
end

function Provider:_cache_get(key)
    local entry = self.cache[key]
    if not entry then
        return nil
    end
    if self.clock() - entry.stored_at > CACHE_TTL then
        self.cache[key] = nil
        return nil
    end
    return entry.value
end

function Provider:_cache_put(key, value)
    local count = 0
    local oldest_key, oldest_time
    for k, entry in pairs(self.cache) do
        count = count + 1
        if not oldest_time or entry.stored_at < oldest_time then
            oldest_key, oldest_time = k, entry.stored_at
        end
    end
    if count >= CACHE_LIMIT and oldest_key and not self.cache[key] then
        self.cache[oldest_key] = nil
    end
    self.cache[key] = { value = value, stored_at = self.clock() }
end

function Provider:_query(term)
    local cleaned = trim(term)
    if not cleaned then
        return {}
    end
    local cache_key = hu_lower(cleaned)
    local cached = self:_cache_get(cache_key)
    if cached then
        return cached
    end
    self:_throttle()
    local data, err = self.http:get_json(API_URL, { q = cleaned })
    if not data then
        error(err or "Moly.hu request failed", 0)
    end
    local rows = {}
    for _i, item in ipairs(data) do
        if type(item) == "table" and trim(item.title) then
            rows[#rows + 1] = item
        end
    end
    self:_cache_put(cache_key, rows)
    return rows
end

function Provider:_neutral(raw, edition, by_isbn)
    local editions = parse_editions(raw)
    local chosen = edition or best_edition_of(editions)
    local languages = parse_languages(raw)
    local series = trim(raw.series)
    local series_index = series and tonumber(raw.series_index) or nil
    local moly_id = (type(raw.id) == "number" or type(raw.id) == "string") and tostring(raw.id) or nil
    local first_year = earliest_year(editions)
    local chosen_year = chosen and chosen.release_year or first_year
    local is_edition = edition ~= nil or by_isbn == true

    local match = {
        provider_id = Provider.id,
        provider_name = Provider.name,
        has_editions = #editions > 1,
        is_edition = is_edition,
        edition_id = is_edition and moly_id and (moly_id .. ":" .. tostring(chosen and chosen.index or 1)) or nil,
        by_isbn = by_isbn == true or nil,
        title = trim(raw.title),
        authors = parse_authors(raw.author),
        description = clean_description(raw),
        series = series,
        series_index = series_index,
        genres = parse_genres(raw),
        language = languages[1],
        publisher = chosen and chosen.publisher or nil,
        isbn = chosen and chosen.isbn or nil,
        cover = chosen and chosen.cover or nil,
        first_published = first_year,
        release_year = chosen_year,
        ref = {
            moly_id = moly_id,
            raw = raw,
            editions = editions,
            languages = languages,
        },
    }
    return match
end

function Provider:_find_by_isbn(meta)
    for _i, isbn in ipairs({ meta.isbn_13 or false, meta.isbn_10 or false }) do
        if isbn then
            local rows = self:_query(isbn)
            if #rows > 0 then
                local matches = {}
                for _j, raw in ipairs(rows) do
                    matches[#matches + 1] = self:_neutral(raw, nil, true)
                end
                return matches
            end
        end
    end
    return nil
end

local function has_strong_hungarian_hit(matches, meta)
    local wanted_title = meta.title and hu_lower(trim(meta.title) or "") or ""
    for _i, match in ipairs(matches) do
        if has_language(match.ref and match.ref.languages, "hu") then
            if wanted_title == "" or token_overlap(wanted_title, match.title or "") >= 0.5 then
                return true
            end
        end
    end
    return false
end

function Provider:_search_rows(meta)
    local title = trim(meta.title)
    local author = meta.authors and trim(meta.authors[1]) or nil
    local merged, seen = {}, {}
    local function add_rows(rows)
        for _i, raw in ipairs(rows) do
            local key = (type(raw.id) == "number" or type(raw.id) == "string") and tostring(raw.id)
                or (hu_lower(raw.title or "") .. "\0" .. hu_lower(tostring(raw.author or "")))
            if not seen[key] then
                seen[key] = true
                merged[#merged + 1] = self:_neutral(raw, nil, false)
            end
        end
    end

    if author and title then
        add_rows(self:_query(author .. " " .. title))
        if not has_strong_hungarian_hit(merged, meta) then
            add_rows(self:_query(title))
        end
    elseif title then
        add_rows(self:_query(title))
    elseif author then
        add_rows(self:_query(author))
    end

    local requested_lang = language_code(meta.language) or nil
    local scored = {}
    for i, match in ipairs(merged) do
        scored[i] = { match = match, score = match_rank(match, meta, requested_lang, i) }
    end
    table.sort(scored, function(a, b)
        return a.score > b.score
    end)

    local results = {}
    for i = 1, math.min(#scored, SEARCH_LIMIT) do
        results[i] = scored[i].match
    end
    return results
end

function Provider:find(meta)
    meta = meta or {}
    local by_isbn = self:_find_by_isbn(meta)
    if by_isbn then
        return by_isbn, "isbn"
    end
    return self:_search_rows(meta), "search"
end

local function usable(match)
    return type(match) == "table" and type(match.ref) == "table"
        and type(match.ref.raw) == "table" and type(match.ref.editions) == "table"
end

function Provider:editions(match, language)
    local code = language_code(language)
    if not usable(match) or code == false then
        return {}, false
    end
    if code and not has_language(match.ref.languages, code) then
        return {}, false
    end
    local out = {}
    for _i, ed in ipairs(sort_editions(match.ref.editions)) do
        out[#out + 1] = self:_neutral(match.ref.raw, ed, false)
    end
    return out, false
end

function Provider:pick_edition(match, language)
    local code = language_code(language)
    if not usable(match) or code == false then
        return nil
    end
    if code and not has_language(match.ref.languages, code) then
        return nil
    end
    local best = best_edition_of(match.ref.editions)
    return best and self:_neutral(match.ref.raw, best, false) or nil
end

return Provider
