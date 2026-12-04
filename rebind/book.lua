local Epub = require("rebind/epub")
local Sidecar = require("rebind/sidecar")

local Book = {}

function Book.is_embedded(path)
    return Epub.is_epub(path)
end

function Book.is_supported(path)
    return Epub.is_epub(path) or Sidecar.is_supported(path)
end

function Book.read_metadata(path, opts)
    if Epub.is_epub(path) then
        return Epub.read_metadata(path, opts)
    end
    if Sidecar.is_supported(path) then
        return Sidecar.read_metadata(path, opts)
    end
    return nil, "unsupported book format"
end

function Book.rewrite(path, changes, keep_backup, opts)
    if Epub.is_epub(path) then
        return Epub.rewrite(path, changes, keep_backup)
    end
    if Sidecar.is_supported(path) then
        return Sidecar.rewrite(path, changes, keep_backup, opts)
    end
    return false, "unsupported book format"
end

return Book
