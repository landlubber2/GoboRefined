-- Pure-Lua ISO/IEC 18004 QR Code encoder (Byte mode, ECC Level M, Versions 1..10).
-- Zero external dependencies; designed for Wi-Fi Hotspot QR codes in GoboRefined Settings.
-- Returns matrix[y][x] (1..size, true = dark module, false = light module), size.
local M = {}

-- GF(256) with primitive polynomial x^8 + x^4 + x^3 + x^2 + 1 (0x11D)
local EXP, LOG = {}, {}
do
   local x = 1
   for i = 0, 254 do
      EXP[i] = x
      LOG[x] = i
      x = x << 1
      if (x & 0x100) ~= 0 then x = x ~ 0x11D end
   end
   for i = 255, 511 do EXP[i] = EXP[i - 255] end
end

local function gf_mul(a, b)
   if a == 0 or b == 0 then return 0 end
   return EXP[LOG[a] + LOG[b]]
end

local function rs_generator(degree)
   local poly = { 1 }
   for i = 0, degree - 1 do
      local next_poly = {}
      for j = 1, #poly + 1 do next_poly[j] = 0 end
      for j = 1, #poly do
         next_poly[j] = next_poly[j] ~ poly[j]
         next_poly[j + 1] = next_poly[j + 1] ~ gf_mul(poly[j], EXP[i])
      end
      poly = next_poly
   end
   return poly
end

local function rs_remainder(data, ec_len)
   local gen = rs_generator(ec_len)
   local rem = {}
   for i = 1, ec_len do rem[i] = 0 end
   for i = 1, #data do
      local factor = data[i] ~ rem[1]
      for j = 1, ec_len - 1 do rem[j] = rem[j + 1] end
      rem[ec_len] = 0
      if factor ~= 0 then
         for j = 1, ec_len do
            rem[j] = rem[j] ~ gf_mul(gen[j + 1], factor)
         end
      end
   end
   return rem
end

-- Version table for ECC Level M:
-- { max_bytes, total_data_cw, ec_per_block, g1_blocks, g1_data, g2_blocks, g2_data, align_coords }
local VERSIONS_M = {
   [1]  = {  14,  16, 10, 1, 16, 0,  0, {} },
   [2]  = {  26,  28, 16, 1, 28, 0,  0, { 6, 18 } },
   [3]  = {  42,  44, 26, 1, 44, 0,  0, { 6, 22 } },
   [4]  = {  62,  64, 18, 2, 32, 0,  0, { 6, 26 } },
   [5]  = {  84,  86, 24, 2, 43, 0,  0, { 6, 30 } },
   [6]  = { 106, 108, 16, 4, 27, 0,  0, { 6, 34 } },
   [7]  = { 122, 124, 18, 4, 31, 0,  0, { 6, 22, 38 } },
   [8]  = { 152, 154, 22, 2, 38, 2, 39, { 6, 24, 42 } },
   [9]  = { 180, 182, 22, 3, 36, 2, 37, { 6, 26, 46 } },
   [10] = { 213, 216, 26, 4, 43, 1, 44, { 6, 28, 50 } },
}

-- 18-bit BCH version information for versions 7..10
local function version_bits(ver)
   local d = ver << 12
   local rem = d
   for i = 17, 12, -1 do
      if (rem & (1 << i)) ~= 0 then rem = rem ~ (0x1F25 << (i - 12)) end
   end
   return d | rem
end

-- 15-bit BCH format information for ECC Level M (00) + mask (0..7)
local function format_bits_m(mask)
   local data = (0 << 3) | mask -- Level M = 00
   local rem = data << 10
   for i = 14, 10, -1 do
      if (rem & (1 << i)) ~= 0 then rem = rem ~ (0x537 << (i - 10)) end
   end
   return ((data << 10) | rem) ~ 0x5412
end

local function make_codewords(payload, ver)
   local info = VERSIONS_M[ver]
   local total_data, ec_len = info[2], info[3]
   local bits = {}
   local function push(val, nbits)
      for i = nbits - 1, 0, -1 do
         bits[#bits + 1] = ((val >> i) & 1)
      end
   end
   -- Mode indicator: Byte = 0100
   push(0x4, 4)
   -- Character count indicator (8 bits for V1..V9, 16 bits for V10+)
   push(#payload, ver <= 9 and 8 or 16)
   for i = 1, #payload do push(payload:byte(i), 8) end
   local cap_bits = total_data * 8
   local term = math.min(4, cap_bits - #bits)
   push(0, term)
   while (#bits % 8) ~= 0 do bits[#bits + 1] = 0 end
   local cw = {}
   for i = 1, #bits, 8 do
      local b = 0
      for j = 0, 7 do b = (b << 1) | bits[i + j] end
      cw[#cw + 1] = b
   end
   local pad = { 0xEC, 0x11 }
   local pi = 1
   while #cw < total_data do
      cw[#cw + 1] = pad[pi]
      pi = (pi == 1) and 2 or 1
   end

   -- Split into RS blocks and interleave
   local g1_n, g1_len, g2_n, g2_len = info[4], info[5], info[6], info[7]
   local dblocks, eblocks = {}, {}
   local pos = 1
   local function add_blocks(count, blen)
      for _ = 1, count do
         local blk = {}
         for j = 1, blen do blk[j] = cw[pos]; pos = pos + 1 end
         dblocks[#dblocks + 1] = blk
         eblocks[#eblocks + 1] = rs_remainder(blk, ec_len)
      end
   end
   add_blocks(g1_n, g1_len)
   add_blocks(g2_n, g2_len)

   local out = {}
   local max_dlen = math.max(g1_len, g2_len)
   for i = 1, max_dlen do
      for b = 1, #dblocks do
         if dblocks[b][i] then out[#out + 1] = dblocks[b][i] end
      end
   end
   for i = 1, ec_len do
      for b = 1, #eblocks do
         out[#out + 1] = eblocks[b][i]
      end
   end
   return out
end

local function mask_cond(mask, r, c)
   if mask == 0 then return ((r + c) % 2) == 0
   elseif mask == 1 then return (r % 2) == 0
   elseif mask == 2 then return (c % 3) == 0
   elseif mask == 3 then return ((r + c) % 3) == 0
   elseif mask == 4 then return ((math.floor(r / 2) + math.floor(c / 3)) % 2) == 0
   elseif mask == 5 then return ((r * c) % 2 + (r * c) % 3) == 0
   elseif mask == 6 then return (((r * c) % 2 + (r * c) % 3) % 2) == 0
   else return (((r + c) % 2 + (r * c) % 3) % 2) == 0
   end
end

local function penalty_score(mat, size)
   local score = 0
   -- Rule 1: adjacent modules in row/col of same color
   for y = 1, size do
      local run, last = 1, mat[y][1]
      for x = 2, size do
         if mat[y][x] == last then
            run = run + 1
            if run == 5 then score = score + 3 elseif run > 5 then score = score + 1 end
         else
            run, last = 1, mat[y][x]
         end
      end
   end
   for x = 1, size do
      local run, last = 1, mat[1][x]
      for y = 2, size do
         if mat[y][x] == last then
            run = run + 1
            if run == 5 then score = score + 3 elseif run > 5 then score = score + 1 end
         else
            run, last = 1, mat[y][x]
         end
      end
   end
   -- Rule 2: 2x2 blocks of same color
   for y = 1, size - 1 do
      for x = 1, size - 1 do
         local c = mat[y][x]
         if mat[y][x + 1] == c and mat[y + 1][x] == c and mat[y + 1][x + 1] == c then
            score = score + 3
         end
      end
   end
   -- Rule 4: dark/light balance
   local dark = 0
   for y = 1, size do
      for x = 1, size do if mat[y][x] then dark = dark + 1 end end
   end
   local pct = (dark * 100) / (size * size)
   score = score + math.floor(math.abs(pct - 50) / 5) * 10
   return score
end

function M.encode(payload)
   assert(type(payload) == "string", "QR payload must be a string")
   local ver
   for v = 1, 10 do
      if #payload <= VERSIONS_M[v][1] then ver = v; break end
   end
   if not ver then return nil, "payload too long (" .. #payload .. " bytes)" end

   local size = 17 + 4 * ver
   local mat, func = {}, {}
   for y = 1, size do
      mat[y], func[y] = {}, {}
      for x = 1, size do mat[y][x], func[y][x] = false, false end
   end

   local function set_func(r0, c0, val)
      local y, x = r0 + 1, c0 + 1
      if y >= 1 and y <= size and x >= 1 and x <= size then
         mat[y][x] = val
         func[y][x] = true
      end
   end

   -- Finder patterns + separators
   local function place_finder(r0, c0)
      for dr = -1, 7 do
         for dc = -1, 7 do
            local r, c = r0 + dr, c0 + dc
            if r >= 0 and r < size and c >= 0 and c < size then
               local dark = (dr >= 0 and dr <= 6 and dc >= 0 and dc <= 6) and
                  (dr == 0 or dr == 6 or dc == 0 or dc == 6 or (dr >= 2 and dr <= 4 and dc >= 2 and dc <= 4))
               set_func(r, c, dark)
            end
         end
      end
   end
   place_finder(0, 0)
   place_finder(0, size - 7)
   place_finder(size - 7, 0)

   -- Timing patterns
   for i = 8, size - 9 do
      set_func(6, i, (i % 2) == 0)
      set_func(i, 6, (i % 2) == 0)
   end

   -- Alignment patterns
   local coords = VERSIONS_M[ver][8]
   for i = 1, #coords do
      for j = 1, #coords do
         local cr, cc = coords[i], coords[j]
         -- Skip the 3 corners occupied by finder patterns
         if not ((i == 1 and j == 1) or (i == 1 and j == #coords) or (i == #coords and j == 1)) then
            for dr = -2, 2 do
               for dc = -2, 2 do
                  local dark = (math.max(math.abs(dr), math.abs(dc)) ~= 1)
                  set_func(cr + dr, cc + dc, dark)
               end
            end
         end
      end
   end

   -- Dark module + reserve format info areas
   set_func(size - 8, 8, true)
   for i = 0, 8 do
      if i ~= 6 then set_func(8, i, false); set_func(i, 8, false) end
   end
   for i = 0, 7 do set_func(8, size - 1 - i, false) end
   for i = 0, 6 do set_func(size - 1 - i, 8, false) end

   -- Version info (V7+)
   if ver >= 7 then
      local vb = version_bits(ver)
      for i = 0, 17 do
         local bit = ((vb >> i) & 1) == 1
         local a, b = math.floor(i / 3), i % 3
         set_func(size - 11 + b, a, bit)
         set_func(a, size - 11 + b, bit)
      end
   end

   -- Place interleaved codewords (zigzag upward/downward right-to-left)
   local cw = make_codewords(payload, ver)
   local total_bits = #cw * 8
   local bi = 0
   local up = true
   local col = size - 1
   while col > 0 do
      if col == 6 then col = col - 1 end
      for step = 0, size - 1 do
         local row = up and (size - 1 - step) or step
         for dx = 0, 1 do
            local c = col - dx
            if not func[row + 1][c + 1] then
               local dark = false
               if bi < total_bits then
                  local byte_idx = (bi >> 3) + 1
                  local bit_pos = 7 - (bi & 7)
                  dark = (((cw[byte_idx] >> bit_pos) & 1) == 1)
                  bi = bi + 1
               end
               mat[row + 1][c + 1] = dark
            end
         end
      end
      up = not up
      col = col - 2
   end

   -- Evaluate all 8 masks and pick the lowest penalty
   local best_mat, best_score = nil, math.huge
   for mask = 0, 7 do
      local cand = {}
      for y = 1, size do
         cand[y] = {}
         for x = 1, size do
            local v = mat[y][x]
            if not func[y][x] and mask_cond(mask, y - 1, x - 1) then v = not v end
            cand[y][x] = v
         end
      end
      -- Write 15-bit format info around finders
      local fb = format_bits_m(mask)
      for i = 0, 5 do cand[9][i + 1] = (((fb >> (14 - i)) & 1) == 1) end
      cand[9][8] = (((fb >> 8) & 1) == 1)
      cand[9][9] = (((fb >> 7) & 1) == 1)
      cand[8][9] = (((fb >> 6) & 1) == 1)
      for i = 0, 5 do cand[6 - i][9] = (((fb >> (5 - i)) & 1) == 1) end
      for i = 0, 6 do cand[size - i][9] = (((fb >> (14 - i)) & 1) == 1) end
      for i = 0, 7 do cand[9][size - 7 + i] = (((fb >> (7 - i)) & 1) == 1) end

      local sc = penalty_score(cand, size)
      if sc < best_score then best_score, best_mat = sc, cand end
   end
   return best_mat, size
end

-- Escape special characters for ZXing / Wi-Fi Alliance WIFI: QR payload
function M.wifi_payload(ssid, password)
   local function esc(s)
      return (tostring(s or ""):gsub("([\\;,:\"])", "\\%1"))
   end
   return "WIFI:T:WPA;S:" .. esc(ssid) .. ";P:" .. esc(password) .. ";;"
end

return M
