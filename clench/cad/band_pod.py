"""Parametric CAD for the Clench band pod (CadQuery). Run:  python3 band_pod.py

Writes STLs into ./stl: a boxy v0 test pod (print this first) and a sleeker v1 concept that is
shaped to sit on the forearm, plus mock-ups of the parts and a mannequin forearm used only for the
concept renders (see ../designs). Every number marked MEASURE is a datasheet guess to check with
calipers once the parts arrive.
"""
import math
import cadquery as cq

OUT = "stl"

# ---- parts (MEASURE all of these) ----
BATT = (36.0, 29.0, 5.0)     # Adafruit #1578 500 mAh LiPo
XIAO = (21.0, 17.8, 3.5)     # XIAO ESP32S3 board incl. headers
SENSOR = (25.0, 18.0, 4.0)   # BioAmp board; real size unknown, check the product page

# ---- pod ----
LEN, WID = 54.0, 34.0        # outer footprint along / across the forearm
TOP = 16.0                   # top of lid above the skin line
SPLIT = 14.2                 # body / lid split height
WALL = 2.0
FOREARM_R = 40.0             # radius the base is shaped to (concept v1)


def save(wp, name, tol=0.05):
    cq.exporters.export(wp, f"{OUT}/{name}.stl", tolerance=tol, angularTolerance=0.1)
    print("wrote", name)


def box(cx, cy, cz, dx, dy, dz):
    return cq.Workplane("XY").box(dx, dy, dz).translate((cx, cy, cz))


# ======================= v1 concept pod =======================
def pod_v1():
    outer = (cq.Workplane("XY").workplane(offset=-4).rect(LEN, WID).extrude(TOP + 4)
             .edges("|Z").fillet(7.0).faces(">Z").edges().fillet(3.2))
    skin = cq.Workplane("YZ").circle(FOREARM_R).extrude(60, both=True).translate((0, 0, -FOREARM_R))
    below = box(0, 0, SPLIT / 2 - 2, 80, 60, SPLIT + 4)             # z from -4 to SPLIT
    above = box(0, 0, SPLIT + (TOP - SPLIT) / 2 + 2, 80, 60, TOP - SPLIT + 4)
    body = outer.intersect(below).cut(skin)
    lid = outer.intersect(above)
    cavity = (cq.Workplane("XY").workplane(offset=2.0).rect(LEN - 2 * WALL, WID - 2 * WALL)
              .extrude(SPLIT - 2.0).edges("|Z").fillet(4.0))
    body = body.cut(cavity)
    # strap wings with a slot the velcro strap threads through
    wings = box(0, 0, 0, 1, 1, 1)
    for s in (-1, 1):
        wing = box(0, s * (WID / 2 + 3.5), 0.5, 30, 9, 6).edges("|Z").fillet(2.0)
        slot = box(0, s * (WID / 2 + 4.5), 0.5, 26, 3.2, 12)
        body = body.union(wing).cut(slot)
    # openings
    body = body.cut(box(-LEN / 2, 0, 7.5, 8, 10, 4))                 # USB-C at the elbow end
    for y in (-8, 0, 8):                                             # three electrode leads, wrist end
        body = body.cut(cq.Workplane("YZ").workplane(offset=LEN / 2 - 4).center(y, 5.5).circle(1.3).extrude(8))
    body = body.cut(box(-10, WID / 2, 8, 9, 6, 4))                   # power slide switch
    lip = (cq.Workplane("XY").workplane(offset=SPLIT - 1.3).rect(LEN - 2 * WALL - 0.8, WID - 2 * WALL - 0.8)
           .extrude(1.3).edges("|Z").fillet(3.6))
    lid = lid.union(lip)
    lid = lid.cut(cq.Workplane("XY").workplane(offset=SPLIT - 2).center(-18, 9).circle(1.5).extrude(6))  # LED
    save(body, "pod_v1_body")
    save(lid, "pod_v1_lid")


# ======================= v0 boxy test pod =======================
def pod_v0():
    h = SPLIT
    body = cq.Workplane("XY").box(LEN, WID, h, centered=(True, True, False))
    cav = cq.Workplane("XY").workplane(offset=2.0).rect(LEN - 2 * WALL, WID - 2 * WALL).extrude(h)
    body = body.cut(cav)
    for s in (-1, 1):
        wing = cq.Workplane("XY").box(30, 9, 4, centered=(True, True, False)).translate((0, s * (WID / 2 + 3.5), 0))
        slot = cq.Workplane("XY").box(26, 3.2, 12, centered=(True, True, False)).translate((0, s * (WID / 2 + 4.5), -2))
        body = body.union(wing).cut(slot)
    body = body.cut(box(-LEN / 2, 0, 7.5, 8, 10, 4))
    for y in (-8, 0, 8):
        body = body.cut(cq.Workplane("YZ").workplane(offset=LEN / 2 - 4).center(y, 5.5).circle(1.3).extrude(8))
    body = body.cut(box(-10, WID / 2, 8, 9, 6, 4))
    lid = cq.Workplane("XY").box(LEN, WID, 1.6, centered=(True, True, False))
    lip = cq.Workplane("XY").box(LEN - 2 * WALL - 0.8, WID - 2 * WALL - 0.8, 1.3, centered=(True, True, False)).translate((0, 0, -1.3))
    lid = lid.union(lip).cut(cq.Workplane("XY").workplane(offset=-2).center(-18, 9).circle(1.5).extrude(6))
    save(body, "pod_v0_body")
    save(lid.translate((0, 0, 0)), "pod_v0_lid")
    # fit-test coupon: same footprint, 3 mm tall, to check the strap slots and the fit on your arm
    gauge = cq.Workplane("XY").box(LEN, WID, 3, centered=(True, True, False))
    for s in (-1, 1):
        gauge = gauge.union(cq.Workplane("XY").box(30, 9, 3, centered=(True, True, False)).translate((0, s * (WID / 2 + 3.5), 0)))
        gauge = gauge.cut(cq.Workplane("XY").box(26, 3.2, 12, centered=(True, True, False)).translate((0, s * (WID / 2 + 4.5), -2)))
    save(gauge, "pod_v0_fit_coupon")


# ======================= parts mock-ups (renders only) =======================
def mocks():
    save(box(3, 0, 5.0, *BATT).edges("|Z").fillet(1.5), "mock_battery")
    save(box(-14.5, 0, 10.0, *XIAO), "mock_xiao")
    save(box(9.5, 0, 10.2, *SENSOR), "mock_sensor")
    save(box(-10, WID / 2 - 3, 8, 8.5, 3.5, 3.5), "mock_switch")


# ======================= mannequin forearm for renders =======================
def r_at(x):
    return 44.0 - 12.0 * x / 220.0


def surf_cone(offset):
    return cq.Solid.makeCone(44.0 + offset, 32.0 + offset, 220.0, cq.Vector(0, 0, 0), cq.Vector(1, 0, 0))


def scene(pod_x=60.0):
    arm = cq.Workplane("XY").add(surf_cone(0))
    save(arm, "scene_forearm", 0.2)
    fist = (cq.Workplane("XY").box(80, 70, 52).edges().fillet(24).translate((220 + 40, 0, 0)))
    save(fist, "scene_fist", 0.2)
    # strap: ring around the arm at the pod, open on top where the pod sits
    ring = cq.Workplane("XY").add(
        cq.Solid.makeCylinder(r_at(pod_x) + 2.0, 26, cq.Vector(pod_x - 13, 0, 0), cq.Vector(1, 0, 0))
    ).cut(cq.Workplane("XY").add(
        cq.Solid.makeCylinder(r_at(pod_x) + 0.2, 26, cq.Vector(pod_x - 13, 0, 0), cq.Vector(1, 0, 0))))
    ring = ring.cut(box(pod_x, 0, r_at(pod_x), 40, 2 * (WID / 2 + 1), 30))
    save(ring, "scene_strap", 0.15)
    # electrodes: 24 mm gel pads that follow the arm surface, two signal + one reference
    pads = None
    for x in (pod_x + 48, pod_x + 78, pod_x + 112):
        shell = cq.Workplane("XY").add(surf_cone(1.4)).cut(cq.Workplane("XY").add(surf_cone(0)))
        keep = cq.Workplane("XY").workplane(offset=0).center(x, 0).circle(12).extrude(80)
        pad = shell.intersect(keep)
        pads = pad if pads is None else pads.union(pad)
    save(pads, "scene_electrodes", 0.1)
    # leads from the pod's wrist-end holes to each pad
    leads = None
    p0 = (pod_x + LEN / 2, r_at(pod_x))
    for y, xe in ((-8, pod_x + 48), (0, pod_x + 78), (8, pod_x + 112)):
        pts = [(pod_x + LEN / 2 + 1, y, r_at(pod_x) + 5.5),
               (pod_x + LEN / 2 + 9, y * 1.6, r_at(pod_x + 30) + 6),
               (xe - 8, y * 0.7, r_at(xe) + 5),
               (xe, 0, r_at(xe) + 1.4)]
        path = cq.Workplane("XY").spline(pts)
        prof = cq.Workplane("YZ").workplane(offset=pts[0][0]).center(pts[0][1], pts[0][2]).circle(0.9)
        try:
            tube = prof.sweep(path, transition="round")
        except Exception as e:
            print("lead sweep failed", e)
            continue
        leads = tube if leads is None else leads.union(tube)
    if leads is not None:
        save(leads, "scene_leads", 0.05)


if __name__ == "__main__":
    import os
    os.makedirs(OUT, exist_ok=True)
    pod_v0()
    pod_v1()
    mocks()
    scene()
