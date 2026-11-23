-- Reading-speed tracker (EMA of forward turn gaps) and auto-K helper.

local M = {}

local Tracker = {}
Tracker.__index = Tracker

function M.new(opts)
    opts = opts or {}
    local t = setmetatable({}, Tracker)
    t.seed_sec_per_page = opts.seed_sec_per_page
    t.alpha = opts.alpha or 0.2
    t.min_gap = opts.min_gap or 2
    t.max_gap = opts.max_gap or 300
    t.last_t = nil
    t.ema = nil
    t.n_samples = 0
    return t
end

function Tracker:on_forward_turn(t)
    if self.last_t ~= nil then
        local gap = t - self.last_t
        if gap >= self.min_gap and gap <= self.max_gap then
            self.ema = (self.ema == nil) and gap
                or self.alpha * gap + (1 - self.alpha) * self.ema
            self.n_samples = self.n_samples + 1
        end
    end
    self.last_t = t
end

function Tracker:sec_per_page()
    if self.ema ~= nil then
        return self.ema
    end
    return self.seed_sec_per_page
end

function Tracker:samples()
    return self.n_samples
end

function M.auto_k(gen_time_s, sec_per_page, k_min, k_max)
    if sec_per_page == nil or sec_per_page <= 0 then
        return nil
    end
    local k = math.ceil(gen_time_s * 1.3 / sec_per_page)
    if k < k_min then
        k = k_min
    end
    if k > k_max then
        k = k_max
    end
    return k
end

function M.median(list)
    local n = #list
    if n == 0 then
        return nil
    end
    local copy = {}
    for i, v in ipairs(list) do
        copy[i] = v
    end
    table.sort(copy)
    if n % 2 == 1 then
        return copy[math.floor(n / 2) + 1]
    end
    return (copy[n / 2] + copy[n / 2 + 1]) / 2
end

-- Append value to list, dropping the oldest entries so at most max_n remain. Returns list.
function M.push_sample(list, value, max_n)
    list[#list + 1] = value
    while #list > max_n do
        table.remove(list, 1)
    end
    return list
end

-- Scene length to plan with. settings has k, k_auto, k_min, k_max.
-- Fixed k when k_auto is off or there is no data yet (no gen_times or no reading speed).
function M.effective_k(settings, gen_times, sec_per_page)
    if not settings.k_auto then
        return settings.k
    end
    local gen = M.median(gen_times or {})
    if gen == nil then
        return settings.k
    end
    return M.auto_k(gen, sec_per_page, settings.k_min, settings.k_max) or settings.k
end

return M
