--- Performs additional setup after installation
--- Documentation: https://mise.jdx.dev/tool-plugin-development.html#postinstall-hook
--- @param ctx {rootPath: string, runtimeVersion: string, sdkInfo: table} Context
function PLUGIN:PostInstall(ctx)
    local sdkInfo = ctx.sdkInfo[PLUGIN.name]
    local target_dir = sdkInfo.path

    local raw_version = (sdkInfo and sdkInfo.version) or ctx.runtimeVersion or ctx.version or "latest"
    local version = tostring(raw_version):gsub("^v", "")

    local os_type = RUNTIME.osType:lower()
    local is_win = (os_type == "windows")

    local function join_path(a, b)
        if not a or a == "" then
            return b
        end
        if not b or b == "" then
            return a
        end
        local sep = is_win and "\\" or "/"
        local clean_a = a:gsub("[\\/]+$", "")
        local clean_b = b:gsub("^[\\/]+", "")
        return clean_a .. sep .. clean_b
    end

    local function test_path(p)
        if not p or p == "" then
            return false
        end
        local f = io.open(p, "r")
        if f ~= nil then
            f:close()
            return true
        end
        return false
    end

    local function log(msg, level)
        io.stderr:write(string.format("[open-webui][%s] %s\n", level or "INFO", msg))
    end

    local function run_cmd(cmd)
        local code = os.execute(cmd)
        if code ~= 0 and code ~= true then
            error(string.format("[open-webui] Command failed with exit code %s: %s", tostring(code), cmd))
        end
    end

    local function capture_cmd(cmd)
        local full_cmd = cmd
        if is_win then
            full_cmd = '%COMSPEC% /d /s /c "' .. cmd .. '"'
        end
        local p = io.popen(full_cmd)
        if not p then
            return ""
        end
        local out = p:read("*a")
        p:close()
        return out or ""
    end

    -- ==============================================================================
    -- 1. HERMETIC ROOTS & DIRECTORY MAPPING
    -- ==============================================================================
    local venv_dir = join_path(target_dir, "venv")
    local private_py_dir = join_path(target_dir, "python")
    local shim_dir = join_path(target_dir, "bin")
    local script_dir = is_win and "Scripts" or "bin"
    local exe_ext = is_win and ".exe" or ""
    local python_bin = join_path(venv_dir, script_dir .. (is_win and "\\python" or "/python") .. exe_ext)
    local shim_bat = join_path(shim_dir, "open-webui.bat")
    local shim_sh = join_path(shim_dir, "open-webui")

    -- Fast-path idempotency check
    if test_path(python_bin) and (test_path(shim_bat) or test_path(shim_sh)) then
        return
    end

    -- Locate uv (Mise shims, CLAUSE_BIN_DIR, PATH, or Mise installs)
    local function probe_uv()
        local clause_home = os.getenv("CLAUSE_HOME") or ""
        local user_home = os.getenv("HOME") or os.getenv("USERPROFILE") or ""
        local mise_shim_rel = is_win and "AppData\\Local\\mise\\shims\\uv.exe" or ".local/share/mise/shims/uv"

        local mise_shims = clause_home ~= "" and join_path(clause_home, mise_shim_rel) or ""
        if mise_shims ~= "" and test_path(mise_shims) then
            return mise_shims
        end

        local alt_shims = join_path(user_home, mise_shim_rel)
        if test_path(alt_shims) then
            return alt_shims
        end

        local clause_bin = os.getenv("CLAUSE_BIN_DIR") or ""
        local direct_uv = clause_bin ~= "" and join_path(clause_bin, "uv" .. exe_ext) or ""
        if direct_uv ~= "" and test_path(direct_uv) then
            return direct_uv
        end

        local cmd_probe = is_win and capture_cmd("where uv.exe 2>nul") or capture_cmd("command -v uv 2>/dev/null")
        local found_uv = cmd_probe:match("^[^\r\n]+")
        if found_uv and found_uv ~= "" and test_path(found_uv) then
            return found_uv
        end

        local mise_uv_base = is_win and join_path(user_home, "AppData\\Local\\mise\\installs\\uv")
            or join_path(user_home, ".local/share/mise/installs/uv")
        local p_find = capture_cmd(
            is_win and ('dir /b /s "' .. mise_uv_base .. '\\uv.exe" 2>nul')
                or ('find "' .. mise_uv_base .. '" -type f -name uv 2>/dev/null')
        )
        local first_found = p_find:match("^[^\r\n]+")
        if first_found and first_found ~= "" and test_path(first_found) then
            return first_found
        end

        return nil
    end

    local uv_exe = probe_uv()
    if not uv_exe then
        log("uv not found on host; provisioning uv via Mise...", "INFO")
        local bootstrap_cmd = is_win and "mise.exe use -g uv@latest" or "mise use -g uv@latest"
        os.execute(bootstrap_cmd)
        uv_exe = probe_uv()
    end

    if not uv_exe then
        log("uv package manager missing. Ensure 'uv' is seeded via Mise.", "FATAL")
        error("[open-webui] Missing prerequisite: uv")
    end

    if not is_win then
        os.execute('chmod +x "' .. uv_exe .. '" 2>/dev/null || true')
    end

    log("Initializing Hermetic Open WebUI Deployment (" .. version .. ")...", "INFO")

    local clause_temp_dir = os.getenv("CLAUSE_TEMP_DIR") or (is_win and (os.getenv("TEMP") or target_dir) or "/tmp")
    local clause_cache_dir = os.getenv("CLAUSE_CACHE_DIR") or join_path(target_dir, "cache")
    local uv_cache_dir = join_path(clause_cache_dir, "uv")
    local uv_python_install_dir = private_py_dir

    local dirs_to_provision = { target_dir, shim_dir, private_py_dir, clause_temp_dir, clause_cache_dir, uv_cache_dir }
    for _, d in ipairs(dirs_to_provision) do
        if not test_path(d) then
            if is_win then
                os.execute('if not exist "' .. d .. '" mkdir "' .. d .. '" >nul 2>&1')
            else
                os.execute('mkdir -p "' .. d .. '"')
            end
        end
    end

    local function run_uv(subcommand)
        if is_win then
            run_cmd(
                string.format(
                    'set "UV_CACHE_DIR=%s" && set "UV_PYTHON_INSTALL_DIR=%s" && "%s" %s',
                    uv_cache_dir,
                    uv_python_install_dir,
                    uv_exe,
                    subcommand
                )
            )
        else
            run_cmd(
                string.format(
                    'UV_CACHE_DIR="%s" UV_PYTHON_INSTALL_DIR="%s" "%s" %s',
                    uv_cache_dir,
                    uv_python_install_dir,
                    uv_exe,
                    subcommand
                )
            )
        end
    end

    local function capture_uv(subcommand)
        if is_win then
            return capture_cmd(
                string.format(
                    'set "UV_CACHE_DIR=%s" && set "UV_PYTHON_INSTALL_DIR=%s" && "%s" %s',
                    uv_cache_dir,
                    uv_python_install_dir,
                    uv_exe,
                    subcommand
                )
            )
        else
            return capture_cmd(
                string.format(
                    'UV_CACHE_DIR="%s" UV_PYTHON_INSTALL_DIR="%s" "%s" %s',
                    uv_cache_dir,
                    uv_python_install_dir,
                    uv_exe,
                    subcommand
                )
            )
        end
    end

    -- ==============================================================================
    -- 2. PROVISION ISOLATED PYTHON 3.12 VIA UV (REQUIRED BY OPEN-WEBUI)
    -- ==============================================================================
    log("Provisioning standalone hermetic Python 3.12 into " .. private_py_dir .. "...", "DEBUG")
    run_uv("python install --quiet --no-bin --no-registry 3.12")

    local base_python_out = capture_uv("python find 3.12")
    local base_python = ""

    for line in base_python_out:gmatch("[^\r\n]+") do
        local trimmed = line:gsub("^%s+", ""):gsub("%s+$", "")
        if trimmed ~= "" and test_path(trimmed) then
            base_python = trimmed
            break
        end
    end

    if base_python == "" or not test_path(base_python) then
        if is_win then
            local p_scan = capture_cmd(string.format('dir /b /s "%s\\python.exe" 2>nul', private_py_dir))
            for line in p_scan:gmatch("[^\r\n]+") do
                local trimmed = line:gsub("^%s+", ""):gsub("%s+$", "")
                if trimmed ~= "" and test_path(trimmed) then
                    base_python = trimmed
                    break
                end
            end
        else
            local p_scan = capture_cmd(
                string.format('find "%s" -type f \\( -name "python3.12" -o -name "python3" \\) 2>/dev/null', private_py_dir)
            )
            for line in p_scan:gmatch("[^\r\n]+") do
                local trimmed = line:gsub("^%s+", ""):gsub("%s+$", "")
                if trimmed ~= "" and test_path(trimmed) then
                    base_python = trimmed
                    break
                end
            end
        end
    end

    if base_python == "" or not test_path(base_python) then
        error("Unable to locate provisioned Python 3.12 in " .. private_py_dir)
    end

    if not test_path(python_bin) then
        log("Creating Open WebUI virtual environment at " .. venv_dir .. "...", "DEBUG")
        run_uv(string.format('venv "%s" --python "%s"', venv_dir, base_python))
    end

    local ownership_marker = join_path(venv_dir, ".open-webui-owned")
    local f_mark = io.open(ownership_marker, "w")
    if f_mark then
        f_mark:write("")
        f_mark:close()
    end

    -- ==============================================================================
    -- 3. INSTALL OPEN-WEBUI INTO HERMETIC VENV
    -- ==============================================================================
    local pkg_spec = (version ~= "" and version ~= "latest") and ("open-webui==" .. version) or "open-webui"
    log("Installing " .. pkg_spec .. " via uv...", "INFO")
    run_uv(string.format('pip install --python "%s" "%s"', python_bin, pkg_spec))

    -- ==============================================================================
    -- 4. GENERATE HERMETIC APPLICATION SHIMS
    -- ==============================================================================
    if is_win then
        local f_cmd = io.open(shim_bat, "w")
        if f_cmd then
            f_cmd:write("@echo off\r\n")
            f_cmd:write("setlocal\r\n")
            f_cmd:write('if not defined DATA_DIR if defined CLAUSE_DATA_DIR set "DATA_DIR=%CLAUSE_DATA_DIR%\\open-webui"\r\n')
            f_cmd:write('if not defined OPENAI_API_BASE_URLS set "OPENAI_API_BASE_URLS=http://127.0.0.1:13305/v1;http://127.0.0.1:13306/v1"\r\n')
            f_cmd:write('if not defined OPENAI_API_KEYS set "OPENAI_API_KEYS=clause-sovereign-local;clause-sovereign-local"\r\n')
            f_cmd:write('if not defined ENABLE_OLLAMA_API set "ENABLE_OLLAMA_API=false"\r\n')
            f_cmd:write('if not defined ANONYMIZED_TELEMETRY set "ANONYMIZED_TELEMETRY=false"\r\n')
            f_cmd:write('if not defined SCARF_NO_ANALYTICS set "SCARF_NO_ANALYTICS=true"\r\n')
            f_cmd:write('"%~dp0..\\venv\\Scripts\\open-webui.exe" %*\r\n')
            f_cmd:write("exit /b %ERRORLEVEL%\r\n")
            f_cmd:close()
        end
    else
        local f_sh = io.open(shim_sh, "w")
        if f_sh then
            f_sh:write("#!/usr/bin/env sh\n")
            f_sh:write('if [ -z "${DATA_DIR:-}" ] && [ -n "${CLAUSE_DATA_DIR:-}" ]; then\n')
            f_sh:write('  export DATA_DIR="${CLAUSE_DATA_DIR}/open-webui"\n')
            f_sh:write("fi\n")
            f_sh:write('export OPENAI_API_BASE_URLS="${OPENAI_API_BASE_URLS:-http://127.0.0.1:13305/v1;http://127.0.0.1:13306/v1}"\n')
            f_sh:write('export OPENAI_API_KEYS="${OPENAI_API_KEYS:-clause-sovereign-local;clause-sovereign-local}"\n')
            f_sh:write('export ENABLE_OLLAMA_API="${ENABLE_OLLAMA_API:-false}"\n')
            f_sh:write('export ANONYMIZED_TELEMETRY="${ANONYMIZED_TELEMETRY:-false}"\n')
            f_sh:write('export SCARF_NO_ANALYTICS="${SCARF_NO_ANALYTICS:-true}"\n')
            f_sh:write('exec "$(dirname "$0")/../venv/bin/open-webui" "$@"\n')
            f_sh:close()
        end
        os.execute('chmod +x "' .. shim_sh .. '"')
    end

    log("Open WebUI successfully provisioned.", "INFO")
end