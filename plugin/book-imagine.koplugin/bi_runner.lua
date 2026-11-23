local ffiutil = require("ffi/util")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local bi_worker = require("bi_worker")
local bi_transport = require("bi_transport")
local bi_index = require("bi_index")
local bi_statusfile = require("bi_statusfile")

local M = {}

-- Start one generation job in a KOReader subprocess; status lines are polled
-- from job.paths.status and forwarded to on_status/on_exit.
function M.start(job, on_status, on_exit)
    local status_path = job.paths.status
    os.remove(status_path)

    logger.info("BookImagine: starting generation subprocess for " .. tostring(job.scene_id or "?"))

    local pid = ffiutil.runInSubProcess(function()
        local deps = {
            post_json = bi_transport.post_json,
            get_json = bi_transport.get_json,
            write_file = bi_index.write_file,
            now = os.time,
            emit = function(t) bi_statusfile.append(status_path, t) end,
        }
        local ok, err = pcall(bi_worker.run_job, job, deps)
        if not ok then
            bi_statusfile.append(status_path, {stage = "error", where = "crash", message = tostring(err)})
        end
    end)

    if not pid then
        logger.info("BookImagine: failed to start generation subprocess")
        on_exit(false)
        return nil
    end

    local handle = { pid = pid, done = false }
    local offset = 0
    local poll
    poll = function()
        local items
        items, offset = bi_statusfile.read_new(status_path, offset)
        for _, item in ipairs(items) do
            on_status(item)
        end
        if ffiutil.isSubProcessDone(pid) then
            local final
            final, offset = bi_statusfile.read_new(status_path, offset)
            for _, item in ipairs(final) do
                on_status(item)
            end
            handle.done = true
            logger.info("BookImagine: generation subprocess finished")
            on_exit(true)
        else
            UIManager:scheduleIn(1, poll)
        end
    end
    handle.cancel = function()
        if not handle.done then
            ffiutil.terminateSubProcess(pid)
            handle.done = true
            UIManager:unschedule(poll)
        end
    end
    UIManager:scheduleIn(1, poll)
    return handle
end

return M
