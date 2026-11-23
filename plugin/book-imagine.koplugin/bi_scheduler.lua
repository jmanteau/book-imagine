-- bi_scheduler: tracks per-scene generation state and decides what to show
-- and what to request as the reader turns pages. Pure Lua, no KOReader deps.

local M = {}

local Scheduler = {}
Scheduler.__index = Scheduler

local FIELDS = { preview = true, full = true, failed = true, shown = true }

function M.new(opts)
    opts = opts or {}
    local self = setmetatable({}, Scheduler)
    self.scenes = opts.scenes or {}
    self.prefetch = opts.prefetch or 3
    self.placement = opts.placement or "preview"
    self.state = {}
    return self
end

-- Lazily create (and return) the state table for a scene id.
function Scheduler:_st(id)
    local st = self.state[id]
    if not st then
        st = { preview = false, full = false, failed = false, shown = false }
        self.state[id] = st
    end
    return st
end

function Scheduler:set_scenes(scenes)
    self.scenes = scenes
end

function Scheduler:mark(id, field, value)
    if not FIELDS[field] then
        error("bi_scheduler: bad field")
    end
    self:_st(id)[field] = value
end

function Scheduler:get(id)
    return self.state[id]
end

-- Index of the scene whose image is due next at `page`, or nil.
function Scheduler:relevant_index(page)
    for i, sc in ipairs(self.scenes) do
        if self.placement == "preview" then
            if sc.first > page then
                return i
            end
        else -- recap
            if sc.first <= page and page <= sc.last then
                return i
            end
        end
    end
    return nil
end

-- Jobs to request: the relevant scene plus `prefetch - 1` following scenes.
function Scheduler:next_jobs(page)
    local ri = self:relevant_index(page)
    if not ri then
        return {}
    end
    local jobs = {}
    local end_i = math.min(ri + self.prefetch - 1, #self.scenes)
    for i = ri, end_i do
        local sc = self.scenes[i]
        local st = self.state[sc.id]
        if not (st and st.failed) then
            if not (st and st.preview) then
                jobs[#jobs + 1] = { scene_id = sc.id, kind = "preview" }
            end
            if not (st and st.full) then
                jobs[#jobs + 1] = { scene_id = sc.id, kind = "full" }
            end
        end
    end
    return jobs
end

-- On a forward single-page turn, decide whether to show a boundary scene.
-- Never mutates state.
function Scheduler:on_page(prev_page, page)
    if page ~= prev_page + 1 then
        return nil
    end
    local id
    for _, sc in ipairs(self.scenes) do
        if self.placement == "preview" then
            if sc.first == page then
                id = sc.id
                break
            end
        else -- recap
            if sc.last + 1 == page then
                id = sc.id
                break
            end
        end
    end
    if not id then
        return nil
    end
    local st = self.state[id]
    if st and st.shown then
        return nil
    end
    if st and st.full then
        return { scene_id = id, image = "full" }
    end
    if st and st.preview then
        return { scene_id = id, image = "preview" }
    end
    return { scene_id = id, late = true }
end

-- Keep a generation running if its scene is the relevant one or the next one.
function Scheduler:keep_running(scene_id, page)
    local ri = self:relevant_index(page)
    if not ri then
        return false
    end
    for i = ri, math.min(ri + 1, #self.scenes) do
        if self.scenes[i].id == scene_id then
            return true
        end
    end
    return false
end

return M
