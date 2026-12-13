local binary = require("richclip.binary")
local config = require("richclip.config")
local stub = require('luassert.stub')

describe("binary tests", function()
    it('exec_richclip', function()
        local stub_get_path = stub(binary, "get_richclip_exe_path")
        stub_get_path.returns("echo")
        local str = binary.exec_richclip({ "-n", "abc", "cde\nefg" })
        assert.equal(str, "abc cde\nefg")
        stub_get_path:revert()
    end)

    it('exec_richclip errors cleanly when binary is missing', function()
        local stub_get_path = stub(binary, "get_richclip_exe_path")
        stub_get_path.returns(nil)
        assert.has_error(function()
            binary.exec_richclip({ "paste" })
        end, '"richclip" binary not found. Run ":RichClip install" to download it.')
        stub_get_path:revert()
    end)

    it('exec_richclip_async', function()
        local str = ""
        local stub_get_path = stub(binary, "get_richclip_exe_path")
        stub_get_path.returns("cat")
        local sysobj = binary.exec_richclip_async({}, function(s) str = s end)
        sysobj:write("some\nthing")
        sysobj:write(nil)
        sysobj:wait()
        assert.equal(str, "some\nthing")
        stub_get_path:revert()
    end)

    it('exec_richclip_async errors cleanly when binary is missing', function()
        local stub_get_path = stub(binary, "get_richclip_exe_path")
        stub_get_path.returns(nil)
        assert.has_error(function()
            binary.exec_richclip_async({ "copy" }, function() end)
        end, '"richclip" binary not found. Run ":RichClip install" to download it.')
        stub_get_path:revert()
    end)

    it('_release_url resolves supported platforms and rejects unsupported ones', function()
        local url, archive, err

        url, archive, err = binary._release_url("0.4.0", "Linux", "x86_64")
        assert.is_nil(err)
        assert.equal("richclip_v0.4.0_x86_64-unknown-linux-musl.tar.gz", archive)
        assert.equal(
            "https://github.com/beeender/richclip/releases/download/v0.4.0/richclip_v0.4.0_x86_64-unknown-linux-musl.tar.gz",
            url
        )

        url, archive, err = binary._release_url("0.4.0", "Darwin", "arm64")
        assert.is_nil(err)
        assert.equal("richclip_v0.4.0_aarch64-apple-darwin.tar.gz", archive)

        url, archive, err = binary._release_url("0.4.0", "Darwin", "x86_64")
        assert.is_nil(err)
        assert.equal("richclip_v0.4.0_x86_64-apple-darwin.tar.gz", archive)

        url, archive, err = binary._release_url("0.4.0", "Windows_NT", "x86_64")
        assert.is_nil(err)
        assert.equal("richclip_v0.4.0_x86_64-pc-windows-msvc.zip", archive)

        url, archive, err = binary._release_url("0.4.0", "Windows_NT", "ARM64")
        assert.is_nil(err)
        assert.equal("richclip_v0.4.0_aarch64-pc-windows-msvc.zip", archive)

        url, archive, err = binary._release_url("0.4.0", "Linux", "aarch64")
        assert.is_nil(url)
        assert.is_not_nil(err)

        url, archive, err = binary._release_url("0.4.0", "FreeBSD", "x86_64")
        assert.is_nil(url)
        assert.is_not_nil(err)
    end)

    it('get_richclip_exe_path resolves config, PATH, and does not auto-download', function()
        local utils = require("richclip.utils")

        local current_file_dir = debug.getinfo(1).source:match('@?(.*/)')
        local current_file_dir_parts = vim.split(current_file_dir, '/')
        local root_dir = table.concat(utils.table_slice(current_file_dir_parts, 1,
            #current_file_dir_parts - 3), '/')
        local mock_richclip_dir = root_dir .. "/tests/data"
        local mock_richclip_path = mock_richclip_dir .. "/richclip"

        local old_bin_dir = binary._bin_dir
        local old_path = vim.env.PATH
        binary._bin_dir = vim.fn.tempname()

        -- Valid specified path
        binary._exe_path = nil
        vim.env.MOCK_RICHCLIP_VER = string.format("%s.%s.%s", binary._major_ver,
            binary._minor_ver, binary._patch_ver)
        config.richclip_path = mock_richclip_path
        assert.equal(mock_richclip_path, binary.get_richclip_exe_path())

        -- Invalid config.richclip_path falls through to PATH
        binary._exe_path = nil
        config.richclip_path = "/nonexistent/richclip"
        vim.env.PATH = mock_richclip_dir .. ":" .. old_path
        assert.equal("richclip", binary.get_richclip_exe_path())

        -- Missing binary returns nil and does NOT auto-download
        local stub_install = stub(binary, "install")
        binary._exe_path = nil
        config.richclip_path = nil
        vim.env.PATH = "/nonexistent"
        assert.is_nil(binary.get_richclip_exe_path())
        assert.stub(stub_install).was_not_called()

        stub_install:revert()
        vim.env.PATH = old_path
        binary._bin_dir = old_bin_dir
        binary._exe_path = nil
        config.richclip_path = nil
    end)

    it('install downloads, extracts, verifies, and installs richclip binary atomically', function()
        local utils = require("richclip.utils")
        local current_file_dir = debug.getinfo(1).source:match('@?(.*/)')
        local current_file_dir_parts = vim.split(current_file_dir, '/')
        local root_dir = table.concat(utils.table_slice(current_file_dir_parts, 1,
            #current_file_dir_parts - 3), '/')
        local mock_richclip_dir = root_dir .. "/tests/data"

        -- Pack tests/data/richclip into a local tar.gz and serve via file://
        local fixture_dir = vim.fn.tempname()
        vim.fn.mkdir(fixture_dir, "p")
        local archive_name = "richclip_test.tar.gz"
        local archive_path = vim.fs.joinpath(fixture_dir, archive_name)
        local tar_ret = vim.system({
            "tar", "-czf", archive_path, "-C", mock_richclip_dir, "richclip"
        }):wait()
        assert.equal(0, tar_ret.code)

        local old_dir = binary._bin_dir
        local tmp_dir = vim.fn.tempname()
        binary._bin_dir = tmp_dir
        binary._exe_path = nil
        vim.env.MOCK_RICHCLIP_VER = string.format("%s.%s.%s", binary._major_ver,
            binary._minor_ver, binary._patch_ver)

        local stub_url = stub(binary, "_release_url")
        stub_url.returns("file://" .. archive_path, archive_name, nil)

        local ok = binary.install()
        local exe_path = vim.fs.joinpath(tmp_dir, vim.fn.has("win32") ~= 0 and "richclip.exe" or "richclip")
        assert.is_true(ok)
        assert.equal(1, vim.fn["executable"](exe_path))
        assert.equal(exe_path, binary._exe_path)

        stub_url:revert()
        vim.fn.delete(fixture_dir, "rf")
        vim.fn.delete(tmp_dir, "rf")
        binary._bin_dir = old_dir
        binary._exe_path = nil
    end)

    it('formats progress bar and parses curl percentage output', function()
        assert.equal("", binary._format_progress(nil))
        assert.equal("[░░░░░░░░░░░░░░░░░░░░] 0%", binary._format_progress(0))
        assert.equal("[██████████░░░░░░░░░░] 50%", binary._format_progress(50))
        assert.equal("[████████████████████] 100%", binary._format_progress(100))

        assert.equal(42.3, binary._parse_curl_percent("\r#### 12.0%\r########## 42.3%"))
        assert.is_nil(binary._parse_curl_percent("no percent here"))
    end)

    it('install supports async mode with on_done callback', function()
        local utils = require("richclip.utils")
        local current_file_dir = debug.getinfo(1).source:match('@?(.*/)')
        local current_file_dir_parts = vim.split(current_file_dir, '/')
        local root_dir = table.concat(utils.table_slice(current_file_dir_parts, 1,
            #current_file_dir_parts - 3), '/')
        local mock_richclip_dir = root_dir .. "/tests/data"

        local fixture_dir = vim.fn.tempname()
        vim.fn.mkdir(fixture_dir, "p")
        local archive_name = "richclip_async.tar.gz"
        local archive_path = vim.fs.joinpath(fixture_dir, archive_name)
        assert.equal(0, vim.system({
            "tar", "-czf", archive_path, "-C", mock_richclip_dir, "richclip"
        }):wait().code)

        local old_dir = binary._bin_dir
        local tmp_dir = vim.fn.tempname()
        binary._bin_dir = tmp_dir
        binary._exe_path = nil
        vim.env.MOCK_RICHCLIP_VER = string.format("%s.%s.%s", binary._major_ver,
            binary._minor_ver, binary._patch_ver)

        local stub_url = stub(binary, "_release_url")
        stub_url.returns("file://" .. archive_path, archive_name, nil)

        local done_ok = nil
        binary.install({
            sync = false,
            on_done = function(ok)
                done_ok = ok
            end,
        })
        vim.wait(5000, function() return done_ok ~= nil end, 20)

        assert.is_true(done_ok)
        local exe_path = vim.fs.joinpath(tmp_dir, vim.fn.has("win32") ~= 0 and "richclip.exe" or "richclip")
        assert.equal(1, vim.fn["executable"](exe_path))

        stub_url:revert()
        vim.fn.delete(fixture_dir, "rf")
        vim.fn.delete(tmp_dir, "rf")
        binary._bin_dir = old_dir
        binary._exe_path = nil
    end)

    it('cancel_install aborts an in-progress async download cleanly', function()
        local orig_system = vim.system
        local killed = false
        vim.system = function()
            return {
                kill = function(_, sig)
                    killed = (sig == "sigterm")
                end,
            }
        end

        local done_ok = nil
        binary.install({
            sync = false,
            on_done = function(ok)
                done_ok = ok
            end,
        })
        assert.is_true(binary._installing)
        assert.is_true(binary.cancel_install())
        assert.is_true(killed)
        assert.is_false(binary._installing)
        assert.is_false(done_ok)
        assert.is_false(binary.cancel_install())

        vim.system = orig_system
    end)
end)
