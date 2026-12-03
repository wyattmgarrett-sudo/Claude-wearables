// Neckband v0: parametric "backwards sunglasses" wearable
// ------------------------------------------------------------
// A flexible U-band that wraps behind your neck (print in TPU), with two
// rigid pods on the front tips (print in PETG):
//   * LEFT tip:  camera pod   (XIAO ESP32S3 Sense, camera facing forward)
//   * RIGHT tip: battery pod  (500 mAh LiPo + talk button on top)
// Wires run between the pods inside a snap-in groove under the band.
//
// HOW TO USE
//   1. Measure yourself (see "Fit" below) and the parts with calipers when they arrive.
//   2. Change the numbers in the sections below.
//   3. Set `part` to what you want, press F6, then File > Export > STL.
//      (Or run tools/export_all.sh to export everything.)
//
// Numbers marked "MEASURE" are estimates from datasheets. Check them with
// calipers against the real parts before printing in PETG.

/* [What to render] */
// assembly | band | size_gauge | camera_pod | camera_pod_lid | battery_pod | battery_pod_lid
part = "assembly";

/* [Fit: measure yourself] */
// Inside width of the U (should clear your neck with ~1 cm each side)
inner_width = 130;
// From the back of your neck to the front tips (tips should sit on your collarbones)
inner_depth = 150;

/* [Band cross-section] */
band_w = 12;       // flat width
band_h = 8;        // thickness
band_round = 3;    // edge rounding (comfort)
// Wire groove under the band: narrow slot that wires snap through into a wider channel
groove_slot = 1.2;      // narrower than the 1.4 mm wire so it snaps in and stays
groove_channel_w = 3.6;
groove_channel_h = 3.0;

/* [Electronics: MEASURE] */
// XIAO ESP32S3 Sense stack (board + Sense expansion board + camera)
xiao_len = 21.0;     // along the USB-C axis
xiao_wid = 17.8;
xiao_stack = 15.0;   // total thickness of the stack, camera side to back
// Camera lens position relative to the cavity center, on the front face
cam_offset_x = 0;
cam_offset_z = 0;
cam_window_inner = 8;    // hole at the lens
cam_window_outer = 15;   // flared opening (wide-angle lenses need room)
// LiPo (Adafruit #1578 is 29 x 36 x 4.75 mm, plus the JST lead)
batt_w = 29;
batt_l = 36;
batt_t = 4.75;
// Tactile button plunger hole
button_hole = 4.2;

/* [Print tuning] */
wall = 2.0;
clearance = 0.3;      // add/remove if parts are too tight/loose
socket_depth = 12;    // how far the band slides into a pod
lid_t = 1.6;
lid_lip = 2.0;

$fn = 64;

// ---------- derived ----------
R_inner = inner_width / 2;
Rc = R_inner + band_w / 2;               // centerline radius of the back arc
arm_len = inner_depth - R_inner;         // straight part of each arm

// ---------- band ----------
module rounded_rect(w, h, r) {
    offset(r = r) offset(delta = -r) translate([-w/2, 0]) square([w, h]);
}

module groove_2d() {
    // slot open at the bottom (bed side), widening into a channel above
    translate([-groove_slot/2, -0.01]) square([groove_slot, 1.2]);
    translate([-groove_channel_w/2, 1.2]) square([groove_channel_w, groove_channel_h]);
}

module band_profile(with_groove = true, h = band_h) {
    difference() {
        rounded_rect(band_w, h, min(band_round, h/2 - 0.01));
        if (with_groove) groove_2d();
    }
}

// U in the XY plane, back of the neck toward -Y, tips toward +Y
module band_shape(with_groove = true, h = band_h) {
    // back arc
    rotate([0, 0, 180]) rotate_extrude(angle = 180)
        translate([Rc, 0]) band_profile(with_groove, h);
    // straight arms
    for (sx = [-1, 1])
        translate([sx * Rc, arm_len, 0]) rotate([90, 0, 0])
            linear_extrude(arm_len) band_profile(with_groove, h);
}

module band() { band_shape(true, band_h); }

// Quick 3 mm-thin outline in PLA to check the size on your neck before
// spending 3+ hours on the TPU band.
module size_gauge() { band_shape(false, 3); }

// ---------- pod helpers ----------
// Pods are built in local coordinates: the band enters through the rear face
// (y = 0) and the pod extends forward (+Y). z = 0 is the band's bottom.
module socket() {
    // hole that the band end slides into
    translate([0, -0.01, 0]) rotate([-90, 0, 0]) mirror([0, 1, 0])
        linear_extrude(socket_depth + 0.01)
            offset(delta = clearance) band_profile(false);
}

module wire_pass(to_y) {
    // wire path from the band groove into the electronics cavity
    translate([0, 0, 2.5]) rotate([-90, 0, 0]) cylinder(d = 4, h = to_y + 1);
}

module rounded_box(size, r = 2) {
    // box with rounded vertical edges, positioned at [0,0,0]..size
    hull() for (x = [r, size[0] - r], y = [r, size[1] - r])
        translate([x, y, 0]) cylinder(r = r, h = size[2]);
}

// ---------- camera pod ----------
cam_cav = [xiao_len + 2 * clearance + 1, xiao_stack + 2 * clearance, xiao_wid + 2 * clearance + 1];
cam_outer = [cam_cav[0] + 2 * wall, socket_depth + wall + cam_cav[1] + wall, max(cam_cav[2] + wall, band_h + 2 * wall)];
cam_z0 = band_h / 2 - cam_outer[2] / 2;   // center the pod on the band
cam_cav_y0 = socket_depth + wall;

module camera_pod() {
    difference() {
        translate([-cam_outer[0] / 2, 0, cam_z0]) rounded_box(cam_outer);
        socket();
        // electronics cavity, open on top for the lid
        translate([-cam_cav[0] / 2, cam_cav_y0, cam_z0 + wall]) cube([cam_cav[0], cam_cav[1], cam_outer[2]]);
        // lid recess
        translate([-cam_cav[0] / 2 - 0.01, cam_cav_y0 - 0.01, cam_z0 + cam_outer[2] - lid_t])
            cube([cam_cav[0] + 0.02, cam_cav[1] + 0.02, lid_t + 1]);
        wire_pass(cam_cav_y0);
        // camera window (flared outward for a wide field of view)
        translate([cam_offset_x, cam_cav_y0 + cam_cav[1] - 0.01, cam_z0 + wall + cam_cav[2] / 2 + cam_offset_z])
            rotate([-90, 0, 0]) cylinder(d1 = cam_window_inner, d2 = cam_window_outer, h = wall + 0.02);
        // USB-C access on the outer side (-X), so you can charge and flash it
        translate([-cam_outer[0] / 2 - 1, cam_cav_y0 + cam_cav[1] / 2 - 5, cam_z0 + wall + cam_cav[2] / 2 - 2.5])
            cube([wall + 2, 10, 5]);
        // "recording" LED light window on the front face
        translate([-cam_cav[0] / 2 + 3, cam_cav_y0 + cam_cav[1] - 0.01, cam_z0 + wall + 3])
            rotate([-90, 0, 0]) cylinder(d = 2.2, h = wall + 0.02);
        // mic port holes on the top-front edge
        for (i = [-1, 0, 1])
            translate([i * 3 + 4, cam_cav_y0 + cam_cav[1] - 0.01, cam_z0 + cam_outer[2] - lid_t - 3])
                rotate([-90, 0, 0]) cylinder(d = 1.2, h = wall + 0.02);
    }
}

module lid(cav) {
    union() {
        cube([cav[0] - clearance, cav[1] - clearance, lid_t]);
        // lip that press-fits into the cavity
        translate([wall / 2, wall / 2, -lid_lip])
            difference() {
                cube([cav[0] - clearance - wall, cav[1] - clearance - wall, lid_lip]);
                translate([1.2, 1.2, -0.01]) cube([cav[0] - clearance - wall - 2.4, cav[1] - clearance - wall - 2.4, lid_lip + 0.02]);
            }
    }
}

module camera_pod_lid() { lid([cam_cav[0], cam_cav[1]]); }

// ---------- battery pod ----------
bat_cav = [batt_w + 2 * clearance + 1, batt_l + 2 * clearance + 4 /* JST lead */, batt_t + 2 * clearance + 2];
bat_outer = [bat_cav[0] + 2 * wall, socket_depth + wall + bat_cav[1] + wall, max(bat_cav[2] + 2 * wall, band_h + 2 * wall)];
bat_z0 = band_h / 2 - bat_outer[2] / 2;
bat_cav_y0 = socket_depth + wall;

module battery_pod() {
    difference() {
        translate([-bat_outer[0] / 2, 0, bat_z0]) rounded_box(bat_outer);
        socket();
        translate([-bat_cav[0] / 2, bat_cav_y0, bat_z0 + wall]) cube([bat_cav[0], bat_cav[1], bat_outer[2]]);
        translate([-bat_cav[0] / 2 - 0.01, bat_cav_y0 - 0.01, bat_z0 + bat_outer[2] - lid_t])
            cube([bat_cav[0] + 0.02, bat_cav[1] + 0.02, lid_t + 1]);
        wire_pass(bat_cav_y0);
    }
}

module battery_pod_lid() {
    difference() {
        lid([bat_cav[0], bat_cav[1]]);
        // talk button near the front edge, pressed with a thumb on the collarbone
        translate([(bat_cav[0] - clearance) / 2, bat_cav[1] - 8, -lid_lip - 1]) cylinder(d = button_hole, h = 10);
    }
}

// ---------- assembly ----------
module assembly() {
    color("DimGray") band();
    // pods slide over the tips (band end goes socket_depth into the pod)
    color("SteelBlue") translate([-Rc, arm_len - socket_depth, 0]) camera_pod();
    color("SteelBlue", 0.9) translate([-Rc - (cam_cav[0] - clearance) / 2, arm_len + wall, cam_z0 + cam_outer[2] - lid_t])
        camera_pod_lid();
    color("Peru") translate([Rc, arm_len - socket_depth, 0]) battery_pod();
    color("Peru", 0.9) translate([Rc - (bat_cav[0] - clearance) / 2, arm_len + wall, bat_z0 + bat_outer[2] - lid_t])
        battery_pod_lid();
}

// ---------- print-ready orientations ----------
if (part == "assembly") assembly();
else if (part == "band") band();
else if (part == "size_gauge") size_gauge();
else if (part == "camera_pod") translate([0, 0, -cam_z0]) camera_pod();
else if (part == "camera_pod_lid") translate([0, 0, lid_lip]) camera_pod_lid();
else if (part == "battery_pod") translate([0, 0, -bat_z0]) battery_pod();
else if (part == "battery_pod_lid") translate([0, 0, lid_lip]) battery_pod_lid();
