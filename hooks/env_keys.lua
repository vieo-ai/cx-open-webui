--- Exports environment variables and path adjustments for Mise
--- Documentation: https://mise.jdx.dev/tool-plugin-development.html#envkeys-hook
--- @param ctx {path: string, version: string} Context
function PLUGIN:EnvKeys(ctx)
    local target_dir = ctx.path
    local os_type = RUNTIME.osType:lower()
    local is_win = (os_type == "windows")

    local function join_path(a, b)
        local sep = is_win and "\\" or "/"
        local clean_a = a:gsub("[\\/]+$", "")
        local clean_b = b:gsub("^[\\/]+", "")
        return clean_a .. sep .. clean_b
    end

    local bin_dir = join_path(target_dir, "bin")
    local clause_data = os.getenv("CLAUSE_DATA_DIR") or ""
    local data_dir = (clause_data ~= "") and join_path(clause_data, "open-webui") or join_path(target_dir, "data")

    return {
        {
            key = "PATH",
            value = bin_dir,
        },
        {
            key = "OPEN_WEBUI_HOME",
            value = target_dir,
        },
        {
            key = "DATA_DIR",
            value = data_dir,
        },
        {
            key = "OPENAI_API_BASE_URLS",
            value = "http://127.0.0.1:13305/v1;http://127.0.0.1:13306/v1",
        },
        {
            key = "OPENAI_API_KEYS",
            value = "clause-sovereign-local;clause-sovereign-local",
        },
        {
            key = "ENABLE_OLLAMA_API",
            value = "false",
        },
        {
            key = "ANONYMIZED_TELEMETRY",
            value = "false",
        },
        {
            key = "SCARF_NO_ANALYTICS",
            value = "true",
        },
    }
end