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

return M
