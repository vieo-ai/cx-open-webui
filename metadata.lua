-- metadata.lua
-- Plugin metadata and configuration
-- Documentation: https://mise.jdx.dev/tool-plugin-development.html#metadata-lua

PLUGIN = { -- luacheck: ignore
    -- Required: Plugin metadata name
    name = "open-webui",

    -- Required: Plugin metadata version
    version = "1.0.0",

    -- Optional: Plugin description
    description = "ClauseOS Hermetic Open WebUI Local AI Interface",

    -- Optional: Plugin author
    author = "vieo-ai",

    -- Optional: License name
    license = "MIT",

    -- Optional: Plugin homepage
    homepage = "https://github.com/vieo-ai/cx-open-webui",

    -- Optional: configured mise tools to add to install-hook PATH
    depends = { "uv" },
}