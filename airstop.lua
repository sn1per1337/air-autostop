-- #includes
local vector = require 'vector';
local ent = require 'gamesense/entity';
local csgo_weapons = require 'gamesense/csgo_weapons';

-- declares
local f = string.format;
local math_sin, math_cos, math_rad, math_abs = math.sin, math.cos, math.rad, math.abs;
local client_set_event_callback, client_camera_angles, client_current_threat, client_trace_bullet = client.set_event_callback, client.camera_angles, client.current_threat, client.trace_bullet;
local globals_curtime = globals.curtime;
local entity_get_prop, entity_get_local_player, entity_get_classname, entity_get_player_weapon, entity_get_origin = entity.get_prop, entity.get_local_player, entity.get_classname, entity.get_player_weapon, entity.get_origin;
local ui_reference, ui_set_callback, ui_get, ui_set, ui_set_visible, ui_new_checkbox, ui_new_slider, ui_new_hotkey = ui.reference, ui.set_callback, ui.get, ui.set, ui.set_visible, ui.new_checkbox, ui.new_slider, ui.new_hotkey;
local renderer = renderer
local cvar = cvar

-- <headers>
local function angle_to_forward(angle_x, angle_y)
    local sy = math_sin(math_rad(angle_y));
    local cy = math_cos(math_rad(angle_y));
    local sp = math_sin(math_rad(angle_x));
    local cp = math_cos(math_rad(angle_x));
    return cp * cy, cp * sy, -sp
end

local function entity_is_ready(ent)
    return globals_curtime() >= entity_get_prop(ent, 'm_flNextAttack')
end

local function entity_can_fire(ent)
    return globals_curtime() >= entity_get_prop(ent, 'm_flNextPrimaryAttack')
end

local function ux_set_callback(ref, callback, force_call)
    ui_set_callback(ref, callback);
    if force_call then
        callback(ref);
    end
end

-- namespace
local reference = {};
local main = {};

-- main code
reference.minimum_damage = ui_reference('RAGE', 'Aimbot', 'Minimum damage');
reference.minimum_damage_override = {ui_reference('RAGE', 'Aimbot', 'Minimum damage override')};
reference.air_strafe = ui_reference('Misc', 'Movement', 'Air strafe');

function main:create_data(flags, velocity)
    return {
        flags = flags or 0,
        velocity = velocity or vector()
    }
end

main.tab = 'RAGE';
main.container = 'Other';

main.master = ui_new_checkbox(main.tab, main.container, 'Enable air-autostop');
main.hotkey = ui_new_hotkey(main.tab, main.container, 'Hotkey', true);
main.show_indicator = ui_new_checkbox(main.tab, main.container, 'Show indicator');
-- Removed: Only on peak of height checkbox

main.cl_sidespeed = cvar.cl_sidespeed;

main.prediction_data = main:create_data();
main.setup_data = main:create_data();

main.tick = -1;
main.height = 18;

main.prev_strafe = nil;

function main:get_minimum_damage()
    if ui_get(reference.minimum_damage_override[1]) and ui_get(reference.minimum_damage_override[2]) then
        return ui_get(reference.minimum_damage_override[3]);
    end
    return ui_get(reference.minimum_damage);
end

function main:restore()
    if self.prev_strafe == nil then return end
    ui_set(reference.air_strafe, self.prev_strafe);
    self.prev_strafe = nil;
end

function main:autostop(cmd, minimum)
    local lp = entity_get_local_player();
    if lp == nil then return self:restore(); end

    local velocity = main.prediction_data.velocity;
    local speed = velocity:length2d();

    if minimum ~= nil and speed < minimum then
        return self:restore();
    end

    local direction = vector(velocity:angles());
    local real_view = vector(client_camera_angles());

    direction.y = real_view.y - direction.y;
    local forward = vector(angle_to_forward(direction.x, direction.y));

    local negative_side_move = -main.cl_sidespeed:get_float();
    local negative_direction = negative_side_move * forward;

    if self.prev_strafe == nil then
        self.prev_strafe = ui_get(reference.air_strafe);
    end

    ui_set(reference.air_strafe, false);

    cmd.in_speed = 1;
    cmd.forwardmove = negative_direction.x;
    cmd.sidemove = negative_direction.y;
end

function main:predict_command(cmd)
    local lp = entity_get_local_player();
    if lp == nil then return end

    local flags = entity_get_prop(lp, 'm_fFlags');
    local velocity = vector(entity_get_prop(lp, 'm_vecVelocity'));

    self.prediction_data = self:create_data(flags, velocity);
end

function main:setup_command(cmd)
    local lp = entity_get_local_player();
    local threat = client_current_threat();

    local wpn = entity_get_player_weapon(lp);
    local name = entity_get_classname(wpn);

    if name == "CWeaponSSG08" then
        ui_set_visible(main.master, true)
    else
        ui_set_visible(main.master, false)
        return self:restore();
    end

    if not ui_get(main.master) then return self:restore(); end
    if not ui_get(main.hotkey) then return self:restore(); end
    if lp == nil or threat == nil then return self:restore(); end
    if wpn == nil or not entity_is_ready(lp) or not entity_can_fire(wpn) then return self:restore(); end

    local max_damage = self:get_minimum_damage();
    local origin = vector(entity_get_origin(lp));
    local pos = max_damage > 91 and vector(entity.hitbox_position(threat, 0)) or vector(entity.hitbox_position(threat, 8));
    local distance = pos:dist(origin);
    -- Removed distance slider check, so infinite range (always allow)
    -- local max_distance = ui_get(self.distance);
    -- if max_distance ~= 0 and distance > max_distance then
    --     return self:restore();
    -- end

    local velocity = vector(entity_get_prop(lp, 'm_vecVelocity'));
    local animstate = ent(lp):get_anim_state();
    if animstate == nil or animstate.on_ground then return self:restore(); end

    local tick = cmd.command_number;
    -- local is_peaking = ui_get(self.on_peak_of_height);
    local is_peak = (math_abs(velocity.z) < self.height);

    local is_scoped = entity_get_prop(lp, 'm_bIsScoped') ~= 0;
    local is_force = true;  -- Always true now since delay is removed and autoscope always on

    local is_downgoing = origin.z < animstate.last_origin_z;

    if not is_force then
        if is_downgoing or not is_peak then return self:restore(); end
    end

    local _, damage = client_trace_bullet(lp, origin.x, origin.y, origin.z, pos.x, pos.y, pos.z);
    local health = entity_get_prop(threat, 'm_iHealth');

    if max_damage > 100 then
        max_damage = health + (max_damage - 100);
    end

    if damage < max_damage then
        return self:restore();
    end

    local data = csgo_weapons(wpn);
    local max_speed = is_scoped and data.max_player_speed_alt or data.max_player_speed;
    max_speed = max_speed * 0.34;

    -- Always autoscope when not scoped
    if not is_scoped then
        cmd.in_attack2 = 1;
    end

    self:autostop(cmd, max_speed);
end

-- Paint callback with indicator toggle
client_set_event_callback('paint', function()
    if ui_get(main.hotkey) then
        local lp = entity_get_local_player();
        local wpn = entity_get_player_weapon(lp);
        local name = entity_get_classname(wpn);
        if name == "CWeaponSSG08" then
            if ui_get(main.show_indicator) then
                renderer.indicator(255, 255, 255, 255, 'Air Autostop');
            end
            ui.set(main.master, true)
            -- Removed visibility for on_peak_of_height
            -- ui_set_visible(main.on_peak_of_height, true);
            -- Removed distance slider visibility
            ui_set_visible(main.show_indicator, true);
        else
            -- Removed visibility for on_peak_of_height
            -- ui_set_visible(main.on_peak_of_height, false);
            -- Removed distance slider visibility
            ui_set_visible(main.show_indicator, false);
        end
    else
        ui.set(main.master, false)
        -- Removed visibility for on_peak_of_height
        -- ui_set_visible(main.on_peak_of_height, false);
        -- Removed distance slider visibility
        ui_set_visible(main.show_indicator, false);
    end
end);

client_set_event_callback('predict_command', function(cmd)
    main:predict_command(cmd);
end);

client_set_event_callback('setup_command', function(cmd)
    main:setup_command(cmd);
end);
