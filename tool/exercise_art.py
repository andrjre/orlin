#!/usr/bin/env python3
"""Draws Orlin's exercise illustrations (one figure, one style, start + finish
frames) and writes the exercise catalogue for the app and the phone site.

    python3 tool/exercise_art.py               # write outputs
    python3 tool/exercise_art.py preview F     # also write an HTML preview to F

Outputs:
  lib/core/exercise_catalog.g.dart   catalogue + drawing ops for the app
  web/index.html                     same data inlined between EXART markers

Drawing ops: [0,x1,y1,x2,y2,colour,width] line, [1,cx,cy,r,colour] circle,
[2,x,y,w,h,radius,colour] rect, [3,colour,x,y,...] polygon,
[4,x1,y1,x2,y2,r1,r2,colour] tapered capsule (rounded limb). Colours: 0 near body, 1 far limbs, 2 prop fill,
3 prop edge/floor, 4 weight, 5 head. Canvas 120 x 84, floor at y=76.
"""
import json, math, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
W, H = 120, 84
FLOOR = 76.0

TORSO, HEAD_R = 23.0, 4.4
UA, FA = 12.5, 11.5
TH, SH, FT = 16.0, 15.5, 4.5
NEAR, FAR, PROP, EDGE, WEIGHT, HEAD, BG = 0, 1, 2, 3, 4, 5, 6
LW, FW, TW = 4.6, 4.2, 6.6


def pol(p, ang, l):
    r = math.radians(ang)
    return (p[0] + math.cos(r) * l, p[1] + math.sin(r) * l)


def angle(a, b):
    return math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))


def ik(root, target, l1, l2, bend):
    """Two-bone IK. bend=+1 / -1 picks the side the middle joint goes."""
    dist = math.dist(root, target)
    dist = min(dist, l1 + l2 - 0.01)
    dist = max(dist, abs(l1 - l2) + 0.01)
    base = angle(root, target)
    c = (l1 * l1 + dist * dist - l2 * l2) / (2 * l1 * dist)
    a = math.degrees(math.acos(max(-1, min(1, c))))
    mid = pol(root, base + bend * a, l1)
    end = pol(mid, angle(mid, target), l2)
    return mid, end


class F:
    def __init__(self):
        self.ops = []

    def line(self, a, b, col, w):
        self.ops.append([0, round(a[0], 1), round(a[1], 1), round(b[0], 1), round(b[1], 1), col, w])

    def circle(self, c, r, col):
        self.ops.append([1, round(c[0], 1), round(c[1], 1), r, col])

    def poly(self, pts, col):
        self.ops.append([3, col] + [round(v, 1) for p in pts for v in p])

    def capsule(self, a, b, r1, r2, col):
        """Tapered limb: round end of radius r1 at a, r2 at b."""
        self.ops.append([4, round(a[0], 1), round(a[1], 1), round(b[0], 1), round(b[1], 1),
                         round(r1, 2), round(r2, 2), col])

    # Classic stick figure: every body line the same weight.
    SW = 2.7        # line width, near side
    SW_FAR = 2.5    # far side

    def _w(self, col):
        return self.SW_FAR if col == FAR else self.SW

    def leg_seg(self, hip, k, a, toe_pt, col, k_=1.0):
        w = self._w(col)
        self.line(hip, k, col, w); self.line(k, a, col, w)
        self.line(a, pol(a, angle(a, toe_pt), 3.6), col, w)

    def arm_seg(self, sh, e, w_, col, k_=1.0, delt=True):
        w = self._w(col)
        self.line(sh, e, col, w); self.line(e, w_, col, w)

    def head_seg(self, sh, hpos, col=None):
        col = HEAD if col is None else col
        self.line(sh, pol(hpos, angle(hpos, sh), HEAD_R), NEAR, self.SW)
        self.circle(hpos, HEAD_R, col)

    def side_torso(self, hip, sh, face, col=NEAR):
        self.line(hip, sh, col, self.SW)

    def front_torso(self, cx, hip_y, top_y, col=NEAR):
        self.line((cx, hip_y), (cx, top_y + 3), col, self.SW)

    def rect(self, x, y, w, h, col=PROP, r=1.5):
        self.ops.append([2, round(x, 1), round(y, 1), round(w, 1), round(h, 1), r, col])

    # ── props ──
    def floor(self):
        self.line((6, FLOOR + 2.6), (114, FLOOR + 2.6), EDGE, 1.2)

    def mat(self, x0=14, x1=106):
        self.rect(x0, FLOOR, x1 - x0, 2.4, PROP, 1.2)

    def bench(self, x0, x1, top=56):
        self.rect(x0, top, x1 - x0, 4.2, PROP, 1.6)
        for x in (x0 + 5, x1 - 5):
            self.line((x, top + 4), (x, FLOOR + 2), EDGE, 2.2)

    def incline(self, seat_x0, seat_x1, top, back_to, back_ang):
        """Seat plus a back pad going from the seat end at back_ang."""
        self.bench(seat_x0, seat_x1, top)
        a = (seat_x0 + 2, top + 1)
        b = pol(a, back_ang, back_to)
        self.line(a, b, PROP, 4.4)

    def chair(self, x, seat=56, w=17, back='right'):
        self.rect(x, seat, w, 3.6, PROP, 1.2)
        for lx in (x + 2.5, x + w - 2.5):
            self.line((lx, seat + 3.6), (lx, FLOOR + 2), EDGE, 2)
        if back:
            bx = x + w - 1.6 if back == 'right' else x + 1.6
            self.line((bx, seat), (bx, seat - 18), EDGE, 2.6)

    def db(self, p, ang=0):
        a, b = pol(p, ang, 3.8), pol(p, ang + 180, 3.8)
        self.line(a, b, WEIGHT, 1.8)
        self.circle(a, 2.5, WEIGHT)
        self.circle(b, 2.5, WEIGHT)

    def plate(self, p, r=6):
        self.circle(p, r, WEIGHT)
        self.circle(p, 1.4, EDGE)

    def cable(self, a, b):
        self.line(a, b, EDGE, 0.9)

    def pulley(self, p):
        self.circle(p, 2.3, EDGE)

    def handle(self, p):
        self.circle(p, 1.9, EDGE)

    def post(self, x, y0=8, y1=FLOOR + 2):
        self.line((x, y0), (x, y1), PROP, 4)

    def wall(self, x):
        self.rect(x, 8, 4.5, FLOOR - 6, PROP, 0.8)

    def bar(self, y, x0=24, x1=96):
        self.line((x0, y), (x1, y), EDGE, 2.6)

    def strap(self, a, b):
        self.line(a, b, EDGE, 1.1)

    def arrow(self, a, b):
        """Small motion arrow from a to b."""
        self.line(a, b, WEIGHT, 1.4)
        ang = angle(a, b)
        self.line(b, pol(b, ang + 150, 3), WEIGHT, 1.4)
        self.line(b, pol(b, ang - 150, 3), WEIGHT, 1.4)

    # ── side-view figure ──
    def fig(self, hip, sh, hand, foot, hand2=None, foot2=None,
            elbow=1, elbow2=None, knee=-1, knee2=None, toe=None, toe2=None,
            head=None, hold=None, hold2=None, face=1):
        """Side view. Give hip, shoulder, hands and ankles; elbows and knees are
        solved. knee/elbow = +1/-1 bend side (in screen-angle sense). toe is the
        foot direction in degrees (default: forward along the facing)."""
        hand2 = hand2 or hand
        foot2 = foot2 or foot
        elbow2 = elbow if elbow2 is None else elbow2
        knee2 = knee if knee2 is None else knee2
        # face: which side the chest is on. +1 = facing right when upright, or
        # lying on the back; -1 = face down (push-ups, planks, bent over left).
        toe = toe if toe is not None else 0
        toe2 = toe2 if toe2 is not None else toe
        tdir = angle(hip, sh)
        # scale shoulder to torso length so proportions never drift
        sh = pol(hip, tdir, TORSO)
        hpos = pol(sh, tdir if head is None else head, 3.4 + HEAD_R)

        def leg(foot, kb, toe, col, k_):
            k, a = ik(hip, foot, TH, SH, kb)
            self.leg_seg(hip, k, a, pol(a, toe, FT + 0.8), col, k_)
            return k, a

        def arm(hand, eb, col, k_):
            e, wr = ik(sh, hand, UA, FA, eb)
            self.arm_seg(sh, e, wr, col, k_)
            return e, wr

        leg(foot2, knee2, toe2, FAR, 0.93)
        _, w2 = arm(hand2, elbow2, FAR, 0.93)
        if hold2: hold2(self, w2)
        self.head_seg(sh, hpos)
        self.side_torso(hip, sh, face)
        leg(foot, knee, toe, NEAR, 1.0)
        _, w1 = arm(hand, elbow, NEAR, 1.0)
        if hold: hold(self, w1)
        return dict(sh=sh, head=hpos, wrist=w1)

    # ── front-view figure ──
    def front(self, hands, feet=None, cx=60, hip_y=None, elbow=1, knee_out=0, hold=None, head_y=None):
        """Front view, mirrored. hands=(x offset from centre, y) for the
        figure's right hand (screen left, mirrored for the other)."""
        if hip_y is None:
            hip_y = FLOOR - TH - SH + 0.5
        feet = feet or (7, FLOOR)
        hipL = hipR = (cx, hip_y)
        top = (cx, hip_y - TORSO)
        shL = shR = (cx, top[1] + 4)
        for hp, s in ((hipL, -1), (hipR, 1)):
            ft = (cx + s * feet[0], feet[1])
            k, a = ik(hp, ft, TH, SH, -s if knee_out else s * 0.0001)
            if knee_out:
                k, a = ik(hp, ft, TH, SH, -s)
            self.leg_seg(hp, k, a, (a[0] + s * 3.4, a[1] + 0.6), NEAR)
        self.front_torso(cx, hip_y, top[1])
        self.head_seg((cx, top[1] + 3), (cx, top[1] - 4.2))
        for shp, s in ((shL, -1), (shR, 1)):
            hx, hy = hands
            tgt = (cx + s * hx, hy)
            e, w = ik(shp, tgt, UA, FA, -s * elbow)
            self.arm_seg(shp, e, w, NEAR)
            if hold: hold(self, w)


def db0(f, w): f.db(w, 0)
def db90(f, w): f.db(w, 90)
def grip(f, w): f.handle(w)


STAND_HIP_Y = FLOOR - 2.2 - (TH + SH) + 0.4   # hip height standing straight


# ═══ drawings ═════════════════════════════════════════════════════════════════
ART = {}


def art(key):
    def deco(fn):
        ART[key] = fn
        return fn
    return deco


# ── push-ups and planks ──
def plank_line(sh, feet_y, extra=0.0):
    """Straight body from shoulders down to toes on feet_y. Returns hip, ankle."""
    L = TORSO + TH + SH + extra
    a = math.degrees(math.asin(max(-1, min(1, (feet_y - sh[1]) / L))))
    hip = pol(sh, a, TORSO)
    ankle = pol(hip, a, TH + SH - 0.05)
    return hip, ankle


def pushup(f, t, hands_y=FLOOR, feet_y=FLOOR - 2.2, hand_x=38, low=10.5):
    """Straight body from the shoulders (over the hands, left) to the toes."""
    f.floor()
    hand = (hand_x, hands_y - 1)
    up = UA + FA - 0.4 if t == 0 else low
    sh = (hand_x + 1, hand[1] - up)
    hip, ankle = plank_line(sh, feet_y)
    f.fig(hip, sh, hand, ankle, elbow=1, knee=1, toe=95, head=angle(hip, sh) - 4, face=-1)
    return hip, sh


@art('push-up')
def _(f, t): pushup(f, t)


def pushup_front(f, t, hx, elbow_out):
    """Seen from the head end: hands on the floor, body going away behind."""
    f.floor()
    cx = 60
    hand_y = FLOOR - 1
    sh_y = hand_y - (UA + FA - 3) if t == 0 else hand_y - 9
    shp = (cx, sh_y)
    for sgn in (-1, 1):
        hand = (cx + sgn * hx, hand_y)
        e, w = ik(shp, hand, UA, FA, sgn * elbow_out)
        f.arm_seg(shp, e, w, NEAR)
    f.circle((cx, sh_y + 3), HEAD_R + 1.1, BG)
    f.circle((cx, sh_y + 3), HEAD_R, HEAD)


@art('push-up-wide')
def _(f, t): pushup_front(f, t, 21, -1)


@art('push-up-diamond')
def _(f, t):
    pushup_front(f, t, 2.2, -1)


@art('push-up-decline')
def _(f, t):
    f.chair(92, seat=56, w=18, back='right')
    pushup(f, t, feet_y=54.5, hand_x=34)


@art('pike-push-up')
def _(f, t):
    f.floor()
    f.chair(88, seat=56, w=16, back='right')
    hand = (40, FLOOR - 1)
    ankle = (92, 53.5)
    if t == 0:
        hip = (64, 35); sh = pol(hip, angle(hip, hand), TORSO)
    else:
        hip = (60, 41); sh = (46, 59)
    f.fig(hip, sh, hand, ankle, elbow=1, knee=1, toe=0, head=angle(hip, sh), face=-1)


@art('plank-side')
def _(f, t):
    f.floor(); f.mat()
    sh = (36, FLOOR - 1.5 - UA)
    if t == 1:
        hip, ankle = plank_line(sh, FLOOR - 2.2)
    else:
        hip = (57, FLOOR - 3.6)
        ankle = (57 + TH + SH - 0.3, FLOOR - 2.4)
    hand = (sh[0] + 11, FLOOR - 1.4)
    f.fig(hip, sh, hand, ankle, hand2=hand, elbow=1, knee=1, toe=-90, head=angle(hip, sh) - 8, face=-1)


# ── squats and lunges ──
def squat(f, t, deep=1.0, hold=None, hands=None, bar=False):
    f.floor()
    ankle = (60, FLOOR - 2.2)
    if t == 0:
        hip = (58, STAND_HIP_Y)
        sh = (59, hip[1] - TORSO)
    else:
        hip = (46 + (1 - deep) * 6, 52 - (1 - deep) * 8)
        sh = pol(hip, -62, TORSO)
    hand = hands(sh) if hands else (sh[0] + 13, sh[1] + 2)
    if bar:
        f.line((sh[0] - 6, sh[1] + 3), (sh[0] + 6, sh[1] + 3), EDGE, 2.2)
        f.plate((sh[0] - 7, sh[1] + 3), 7)
    f.fig(hip, sh, hand, ankle, elbow=1, knee=-1, hold=hold, head=-80)


@art('squat')
def _(f, t): squat(f, t, hands=lambda sh: (sh[0] + 22, sh[1] + 3) if t else (sh[0] + 2, sh[1] + 23))


@art('goblet-squat')
def _(f, t): squat(f, t, hands=lambda sh: (sh[0] + 7, sh[1] + 5), hold=db90)


@art('smith-squat')
def _(f, t):
    f.post(30); f.post(90)
    squat(f, t, hands=lambda sh: (sh[0] - 3, sh[1] - 2), bar=True)


@art('wall-sit')
def _(f, t):
    f.floor(); f.wall(34)
    if t == 0:
        hip = (42, STAND_HIP_Y - 1); foot = (50, FLOOR - 2.2)
    else:
        hip = (43, 52); foot = (60, FLOOR - 2.2)
    sh = (42, hip[1] - TORSO)
    f.fig(hip, sh, (hip[0] + 3, hip[1] + 4), foot, elbow=-1, knee=-1, head=-90)


def lunge(f, t, back_x=34, front_x=80, back_up=False, hold=None, front_foot_y=FLOOR - 2.2, back_foot_y=FLOOR - 2.2):
    f.floor()
    if t == 0:
        hip = (58, STAND_HIP_Y)
        f.fig(hip, (58, hip[1] - TORSO), (58, hip[1] + 2), (60, FLOOR - 2.2), foot2=(56, FLOOR - 2.2),
              elbow=1, knee=-1, hold=hold, hold2=hold)
    else:
        hip = (56, 53)
        f.fig(hip, (56, hip[1] - TORSO), (56, hip[1] + 2), (72, front_foot_y),
              foot2=(38, FLOOR - 4), knee=-1, knee2=1, toe2=20,
              hold=hold, hold2=hold)


@art('lunge-reverse')
def _(f, t): lunge(f, t)


@art('lunge-walking')
def _(f, t): lunge(f, t, hold=db90)


@art('split-squat')
def _(f, t):
    f.floor()
    f.rect(16, 54, 26, 22, PROP, 3)
    hip = (62, STAND_HIP_Y + 2) if t == 0 else (60, 51)
    f.fig(hip, (hip[0] + 1, hip[1] - TORSO), (hip[0] + 1, hip[1] + 2), (80, FLOOR - 2.2),
          foot2=(38, 52.5), knee=-1, knee2=1, toe2=190)


# ── hinges and back ──
@art('rdl')
def _(f, t):
    f.floor()
    if t == 0:
        hip = (58, STAND_HIP_Y); sh = (60, hip[1] - TORSO)
    else:
        hip = (50, STAND_HIP_Y + 1.5); sh = pol(hip, -12, TORSO)
    hand = (sh[0] + 1, sh[1] + 22)
    f.fig(hip, sh, hand, (60, FLOOR - 2.2), knee=-1, hold=db0, head=angle(hip, sh))


@art('rdl-single')
def _(f, t):
    f.floor()
    if t == 0:
        hip = (58, STAND_HIP_Y); sh = (60, hip[1] - TORSO)
        f.fig(hip, sh, (sh[0], sh[1] + 23), (60, FLOOR - 2.2), foot2=(54, FLOOR - 5), knee=-1)
    else:
        hip = (52, STAND_HIP_Y + 1); sh = pol(hip, -5, TORSO)
        f.fig(hip, sh, (sh[0] - 1, sh[1] + 23), (56, FLOOR - 2.2), foot2=pol(hip, 182, TH + SH - 1),
              knee=-1, knee2=1, toe2=90, head=-2)


@art('superman')
def _(f, t):
    f.floor(); f.mat()
    hip = (62, FLOOR - 4)
    lift = 0 if t == 0 else 1
    sh = (39, FLOOR - 4 - lift * 5)
    f.fig(hip, sh, (sh[0] - 22, sh[1] - lift * 6 + 0.5), (96, FLOOR - 3 - lift * 6),
          elbow=1, knee=1, toe=95, head=180 - lift * 15, face=-1)


def top_body(f, arms, lifted):
    """Seen from above, lying face down. arms: (elbow (dx, y), hand (dx, y)) for
    the figure's right arm, mirrored. lifted adds a shadow under the arms."""
    cx = 60
    sh_y, hip_y = 30, 52
    def limbs(col, dx=0, dy=0):
        for sgn in (-1, 1):
            shp = (cx + dx, sh_y + dy)
            e = (cx + sgn * arms[0][0] + dx, arms[0][1] + dy)
            h = (cx + sgn * arms[1][0] + dx, arms[1][1] + dy)
            f.arm_seg(shp, e, h, col)
    if lifted:
        limbs(PROP, 2.2, 2.6)
    for sgn in (-1, 1):
        k = (cx + sgn * 4, hip_y + 15); a = (cx + sgn * 5, hip_y + 30)
        f.leg_seg((cx, hip_y), k, a, (a[0] + sgn * 0.5, a[1] + 4), NEAR)
    f.line((cx, hip_y), (cx, sh_y - 2), NEAR, f.SW)
    f.circle((cx, sh_y - 7.5), HEAD_R, HEAD)
    limbs(NEAR)


def prone_arms(f, t, shape):
    f.floor(); f.mat()
    hip = (66, FLOOR - 4)
    sh = (43, FLOOR - 4.5)
    lift = 5 if t else 0
    if shape == 'Y':
        hand = (sh[0] - 23, sh[1] - lift - 1)
    elif shape == 'T':
        hand = (sh[0] - 2, sh[1] - lift - 3)
    else:  # W: elbows bent, hands by the head
        hand = (sh[0] - 10, sh[1] - lift - 2)
    f.fig(hip, sh, hand, (100, FLOOR - 2.5), elbow=1 if shape != 'W' else -1, knee=1, toe=95, head=185 - lift * 2)


def prone_side(f, hand, elbow, lift):
    f.floor(); f.mat()
    hip = (68, FLOOR - 4)
    sh = (45, FLOOR - 5 - lift)
    f.fig(hip, sh, hand, (100, FLOOR - 2.4), elbow=elbow, knee=1, toe=95, head=184 - lift * 2, face=-1)


@art('prone-y')
def _(f, t):
    prone_side(f, (22, FLOOR - 2.2) if t == 0 else (23, FLOOR - 15), 1, 0 if t == 0 else 1.5)


@art('prone-t')
def _(f, t):
    """Seen from the head end, lying face down: arms out in a T."""
    f.floor(); f.mat()
    cx, y = 60, FLOOR - 4
    lift = 0 if t == 0 else 9
    if lift:  # shadows on the floor
        for sgn in (-1, 1):
            f.line((cx + sgn * 4, FLOOR - 0.4), (cx + sgn * 33, FLOOR - 0.4), PROP, 2.6)
    for sgn in (-1, 1):
        shp = (cx, y)
        hand = (cx + sgn * 33, FLOOR - 2.2 - lift)
        e = ((shp[0] + hand[0]) / 2, (shp[1] + hand[1]) / 2 - 0.4)
        f.arm_seg(shp, e, hand, NEAR)
    f.circle((cx, y + 0.5), HEAD_R + 1.1, BG)
    f.circle((cx, y + 0.5), HEAD_R, HEAD)


@art('prone-w')
def _(f, t):
    prone_side(f, (36, FLOOR - 2.2) if t == 0 else (36, FLOOR - 11), -1, 0 if t == 0 else 1.5)


@art('snow-angel')
def _(f, t):
    f.mat(14, 106)
    if t == 0:
        top_body(f, [(11, 42), (13, 53)], True)
    else:
        top_body(f, [(16, 18), (21, 6)], True)


# ── floor core ──
def lying(f, t, knees_up=True, shoulders_up=0.0, legs_up=0.0, bench=False):
    if bench:
        f.floor(); f.bench(26, 92, 56)
        base = 55.5
    else:
        f.floor(); f.mat()
        base = FLOOR - 2.2
    hip = (64, base - 1.5)
    sh = pol(hip, 180 + shoulders_up, TORSO)
    if knees_up and legs_up == 0:
        foot = (84, base)
        f.fig(hip, sh, (sh[0] + 3, sh[1] - 10), foot, elbow=1, knee=-1, toe=0, head=180 + shoulders_up + 20)
    else:
        a = -legs_up
        foot = pol(hip, a, TH + SH - (8 if knees_up else 0.5))
        hand = (sh[0] + 22, sh[1] + 0.8) if not bench else (sh[0] - 4, sh[1] + 3)
        f.fig(hip, sh, hand, foot, elbow=-1 if not bench else 1, knee=-1 if knees_up else 1,
              toe=a - 90 if legs_up > 40 else 0, head=180 + shoulders_up + 10)


@art('crunch')
def _(f, t): lying(f, t, shoulders_up=0 if t == 0 else 30)


@art('reverse-crunch')
def _(f, t):
    f.floor(); f.mat()
    sh = (38, FLOOR - 4)
    if t == 0:
        hip = (61, FLOOR - 3.8); foot = (84, FLOOR - 18)
    else:
        hip = (62, FLOOR - 10); foot = (58, FLOOR - 40)
    f.fig(hip, sh, (sh[0] + 22, FLOOR - 2.6), foot, elbow=-1, knee=-1, toe=-10 if t == 0 else -70, head=185)


@art('leg-raise')
def _(f, t): lying(f, t, knees_up=False, legs_up=4 if t == 0 else 85)


@art('leg-raise-bench')
def _(f, t): lying(f, t, knees_up=False, legs_up=0 if t == 0 else 80, bench=True)


@art('side-leg-raise')
def _(f, t):
    # lying on the side, seen from the front: top leg lifts
    f.floor(); f.mat()
    y = FLOOR - 4
    f.leg_seg((60, y + 0.5), (78, y + 1), (95, y + 1.5), (97, y - 2.5), FAR, 0.93)  # bottom leg
    f.head_seg((36, y - 1), (29, y - 5))
    f.arm_seg((36, y - 2), (27, y - 2), (24, y - 9), NEAR)  # arm under head
    f.line((60, y), (37, y - 0.5), NEAR, f.SW)               # torso
    ang = 0 if t == 0 else -32
    hp = (60, y - 1.5); k = pol(hp, ang, TH); a = pol(k, ang, SH)
    f.leg_seg(hp, k, a, pol(a, ang - 90, FT + 0.8), NEAR)
    if t: f.arrow((100, y - 8), (93, y - 20))


@art('glute-bridge-single')
def _(f, t):
    f.floor(); f.mat()
    sh = (34, FLOOR - 4)
    foot = (78, FLOOR - 2.2)
    hip = (56, FLOOR - 3.8) if t == 0 else pol(sh, -21, TORSO)
    # planted leg behind (far); raised leg straight, in line with its thigh
    k, _ = ik(hip, foot, TH, SH, -1)
    a = angle(hip, k) - (10 if t == 0 else 0)
    up = pol(hip, a, TH + SH - 0.1)
    f.fig(hip, sh, (sh[0] + UA + FA - 1, FLOOR - 2.4), up, foot2=foot, elbow=1, knee=-1, knee2=-1,
          toe=a - 80, toe2=0, head=185)


# ── standing arms ──
def standing(f, hand, elbow=1, hold=None, hand2=None, hold2=None, x=58, lean=0):
    f.floor()
    hip = (x, STAND_HIP_Y)
    sh = (x + lean, hip[1] - TORSO)
    return f.fig(hip, sh, hand, (x + 2, FLOOR - 2.2), hand2=hand2, foot2=(x - 2, FLOOR - 2.2),
                 elbow=elbow, knee=-1, hold=hold, hold2=hold2)


@art('curl')
def _(f, t):
    sh_y = STAND_HIP_Y - TORSO
    hand = (61, sh_y + 23.5) if t == 0 else (66, sh_y + 3)
    standing(f, hand, elbow=-1, hold=db0)


@art('hammer-curl')
def _(f, t):
    f.floor()
    sh_y = STAND_HIP_Y - TORSO + 3.2
    hands = (11.5, sh_y + 22.5) if t == 0 else (12, sh_y + 4)
    f.front(hands, elbow=1, hold=db90, feet=(5, FLOOR - 2.2))


@art('overhead-triceps')
def _(f, t):
    sh_y = STAND_HIP_Y - TORSO
    hand = (54, sh_y - 1) if t == 0 else (60, sh_y - 23)
    standing(f, hand, elbow=1, hold=db90)


@art('arnold-press')
def _(f, t):
    f.floor(); f.bench(44, 80, 56)
    hip = (60, 53); sh = (60, 30)
    hand = (64, 24) if t == 0 else (60, 7)
    f.fig(hip, sh, hand, (78, FLOOR - 2.2), knee=-1, elbow=-1, hold=db0)


@art('calf-raise')
def _(f, t):
    f.floor()
    up = 4 if t else 0
    hip = (58, STAND_HIP_Y - up)
    sh = (58.5, hip[1] - TORSO)
    f.fig(hip, sh, (59, hip[1] + 3), (60, FLOOR - 2.2 - up), foot2=(57, FLOOR - 2.2 - up),
          knee=-1, toe=(0 if t == 0 else 50), hold=db90)


@art('calf-raise-single')
def _(f, t):
    f.floor(); f.rect(52, FLOOR - 4, 30, 4, PROP, 1.2); f.wall(84)
    up = 3.5 if t else 0
    hip = (62, STAND_HIP_Y - 4 - up)
    sh = (63, hip[1] - TORSO)
    f.fig(hip, sh, (83, sh[1] + 6), (62, FLOOR - 6.2 - up), foot2=(57, FLOOR - 14 - up),
          knee=-1, knee2=1, toe=(10 if t else -10), toe2=110)


# ── front-view moves ──
@art('lateral-raise')
def _(f, t):
    f.floor()
    sh_y = STAND_HIP_Y - TORSO + 2.5
    hands = (13, sh_y + 21) if t == 0 else (32, sh_y + 1)
    f.front(hands, elbow=0.0001, hold=lambda f, w: f.handle(w))
    f.pulley((12, FLOOR - 1)); f.pulley((108, FLOOR - 1))


@art('cable-fly')
def _(f, t):
    f.floor(); f.post(10); f.post(110)
    sh_y = STAND_HIP_Y - TORSO + 2.5
    hands = (28, sh_y + 20) if t == 0 else (5, sh_y - 6)
    f.front(hands, elbow=0.4, hold=lambda f, w: (f.cable((10 if w[0] < 60 else 110, FLOOR - 8), w), f.handle(w)))


@art('pec-deck')
def _(f, t):
    f.floor()
    f.rect(52, 14, 16, 40, PROP, 3)  # back pad
    f.rect(46, 52, 28, 5, PROP, 1.5)
    sh_y = 48 - TORSO + 2.5
    hands = (31, sh_y - 2) if t == 0 else (5, sh_y - 2)
    f.front(hands, hip_y=50, feet=(9, FLOOR), elbow=-1, hold=lambda f, w: f.rect(w[0] - 2.5, w[1] - 9, 5, 16, PROP, 2))


@art('abductor')
def _(f, t):
    f.floor(); f.rect(48, 16, 24, 32, PROP, 3); f.rect(40, 48, 40, 6, PROP, 2)
    hip_y = 50
    feet = (8 if t == 0 else 22, 64)
    f.front((14, hip_y - 4), feet=feet, hip_y=hip_y, knee_out=1)


@art('pallof')
def _(f, t):
    f.floor(); f.post(104)
    sh = STAND_HIP_Y - TORSO
    hand = (63, sh + 13) if t == 0 else (84, sh + 11)
    standing(f, hand, elbow=-1, hold=lambda f, w: (f.cable((104, sh + 12), w), f.handle(w)))


@art('face-pull')
def _(f, t):
    f.floor(); f.post(104); f.pulley((104, 22))
    sh = STAND_HIP_Y - TORSO
    hand = (84, 25) if t == 0 else (68, 22)
    standing(f, hand, elbow=1 if t else -1, hold=lambda f, w: (f.cable((104, 22), w), f.handle(w)), lean=-2)


# ── seated machines ──
def seat(f, x0=44, x1=76, top=54, back=True, back_x=None):
    f.floor()
    f.rect(x0, top, x1 - x0, 5, PROP, 1.6)
    f.line(((x0 + x1) / 2, top + 5), ((x0 + x1) / 2, FLOOR + 2), EDGE, 3)
    if back:
        bx = back_x if back_x is not None else x0 + 2
        f.rect(bx - 3, top - 30, 5, 30, PROP, 2)


def seated(f, hand, elbow=1, hold=None, lean=0, hip=(52, 51), foot=(80, FLOOR - 2.2), knee=-1, toe=None):
    sh = pol(hip, -90 + lean, TORSO)
    return f.fig(hip, sh, hand, foot, elbow=elbow, knee=knee, hold=hold, toe=toe)


@art('chest-press')
def _(f, t):
    seat(f)
    hand = (64, 33) if t == 0 else (80, 31)
    seated(f, hand, elbow=1, hold=grip)
    f.line((hand[0] + 2, hand[1]), (100, 28), EDGE, 2.2); f.post(100, 10)


@art('shoulder-press')
def _(f, t):
    seat(f)
    hand = (59, 24) if t == 0 else (57, 4)
    seated(f, hand, elbow=-1, hold=grip)


@art('seated-row')
def _(f, t):
    f.floor(); f.rect(30, 58, 46, 4, PROP, 1.5); f.rect(88, 50, 4, 26, PROP, 1); f.pulley((96, 44))
    hip = (44, 55)
    lean = 8 if t == 0 else -6
    hand = (80, 44) if t == 0 else (58, 42)
    sh = pol(hip, -90 + lean, TORSO)
    f.fig(hip, sh, hand, (86, 64), elbow=1, knee=-1, toe=-80,
          hold=lambda f, w: (f.cable((96, 44), w), f.handle(w)))


@art('leg-extension')
def _(f, t):
    seat(f, back_x=46)
    hip = (52, 51)
    foot = (60, FLOOR - 4) if t == 0 else (82, 50)
    sh = pol(hip, -96, TORSO)
    f.fig(hip, sh, (66, 52), foot, elbow=1, knee=-1, toe=0)
    f.rect(foot[0] - 2.5, foot[1] - 1, 5, 5, WEIGHT, 2.5)


@art('leg-curl')
def _(f, t):
    seat(f, back_x=46)
    hip = (52, 51)
    foot = (82, 49) if t == 0 else (62, 70)
    sh = pol(hip, -96, TORSO)
    f.fig(hip, sh, (66, 52), foot, elbow=1, knee=-1, toe=-20 if t == 0 else 20)
    f.rect(foot[0] - 2.5, foot[1] + 1, 5, 5, WEIGHT, 2.5)
    f.rect(62, 44, 14, 4, PROP, 2)


@art('leg-press')
def _(f, t):
    f.floor()
    f.line((28, 66), (52, 30), PROP, 6)   # back rest
    f.rect(26, 62, 30, 5, PROP, 1.5)
    hip = (44, 60)
    sh = pol(hip, -120, TORSO)
    plate_x = 64 if t == 0 else 90
    f.line((plate_x, 26), (plate_x + 10, 48), PROP, 5)
    foot = (plate_x + 3, 34)
    f.fig(hip, sh, (46, 54), foot, elbow=1, knee=-1, toe=-60)


@art('dip-machine')
def _(f, t):
    seat(f)
    hand = (50, 36) if t == 0 else (55, 64)
    seated(f, hand, elbow=1, hold=grip)


@art('triceps-machine')
def _(f, t):
    seat(f)
    f.rect(58, 32, 20, 4, PROP, 2)
    hand = (74, 17) if t == 0 else (84, 38)
    seated(f, hand, elbow=-1, hold=grip)


@art('rear-delt-fly')
def _(f, t):
    f.floor()
    f.rect(52, 18, 16, 32, PROP, 3)
    f.rect(44, 50, 32, 5, PROP, 1.5)
    sh_y = 48 - TORSO + 2.5
    hands = (6, sh_y + 1) if t == 0 else (32, sh_y + 1)
    f.front(hands, hip_y=50, feet=(9, FLOOR), elbow=0.0001, hold=lambda f, w: f.handle(w))


# ── bench work ──
@art('incline-press')
def _(f, t):
    f.floor()
    f.rect(44, 56, 34, 4.5, PROP, 1.6)
    f.line((48, 57), (30, 24), PROP, 5)
    f.line((60, 60), (60, FLOOR + 2), EDGE, 3)
    hip = (52, 53)
    sh = pol(hip, angle((48, 57), (30, 24)), TORSO)
    sh = (sh[0] + 3, sh[1])
    hand = (sh[0] + 7, sh[1] + 2) if t == 0 else (sh[0] + 14, sh[1] - 18)
    f.fig(hip, sh, hand, (78, FLOOR - 2.2), elbow=1 if t == 0 else -1, knee=-1, hold=db0, head=angle(hip, sh))


@art('one-arm-row')
def _(f, t):
    f.floor(); f.bench(24, 54, 54)
    hip = (72, 42)
    sh = (49, 40)
    hand = (sh[0] + 1, sh[1] + 23) if t == 0 else (62, 37)
    f.fig(hip, sh, hand, (84, FLOOR - 2.2), hand2=(44, 53.5), foot2=(66, FLOOR - 2.2),
          elbow=1, elbow2=1, knee=-1, hold=db90, head=185, face=-1, toe=180)


@art('bench-dip')
def _(f, t):
    f.floor(); f.chair(26, seat=54, w=18, back='left')
    hand = (42, 53)
    hip = (48, 52) if t == 0 else (49, 64)
    sh = (47, hip[1] - TORSO)
    f.fig(hip, sh, hand, (86, FLOOR - 2.2), elbow=1, knee=-1, toe=-70, head=-90)


@art('bodyweight-triceps')
def _(f, t):
    f.floor(); f.chair(18, seat=52, w=16, back='left')
    hands = (30, 50)
    ankle = (98, FLOOR - 2.2)
    sh = (32, 36) if t == 0 else (40, 46)
    hip = pol(ankle, angle(ankle, sh), math.dist(ankle, sh) - TORSO)
    f.fig(hip, sh, hands, ankle, elbow=1 if t == 0 else -1, knee=1, toe=95, head=angle(hip, sh), face=-1)


@art('table-row')
def _(f, t):
    f.floor()
    f.rect(18, 34, 46, 4, PROP, 1.5)
    for x in (21, 61):
        f.line((x, 38), (x, FLOOR + 2), EDGE, 2.6)
    hand = (40, 39.5)
    ankle = (104, FLOOR - 2.2)
    sh = (38, 60) if t == 0 else (39, 46)
    hip = pol(ankle, angle(ankle, sh), math.dist(ankle, sh) - TORSO)
    f.fig(hip, sh, hand, ankle, elbow=-1, knee=1, toe=-80, head=angle(hip, sh))


# ── hanging and suspension ──
@art('hanging-knee-raise')
def _(f, t):
    f.bar(3)
    hand = (60, 4)
    sh = (60, 4 + UA + FA - 0.5)
    hip = (60, sh[1] + TORSO)
    foot = (61, hip[1] + TH + SH - 0.5) if t == 0 else (70, hip[1] + 6)
    if t:
        hip = (59, sh[1] + TORSO - 1)
    f.fig(hip, sh, hand, foot, elbow=1, knee=-1 if t else 1, toe=90 if t == 0 else 60)


@art('assisted-pull-up')
def _(f, t):
    f.bar(4)
    hand = (60, 5)
    sh = (60, 5 + UA + FA - 0.5) if t == 0 else (60, 14)
    hip = (60, sh[1] + TORSO)
    ankle = (hip[0] - 13, hip[1] + 18)
    f.rect(52, hip[1] + 16.5, 18, 3.5, PROP, 1.5)
    f.line((61, hip[1] + 20), (61, FLOOR + 2), EDGE, 3)
    f.floor()
    f.fig(hip, sh, hand, ankle, elbow=1, knee=-1, toe=180, head=-90)


@art('suspension-row')
def _(f, t):
    f.floor(); f.pulley((40, 6))
    ankle = (92, FLOOR - 2.2)
    if t == 0:
        sh = (50, 44)
        hand = (44, 24)
    else:
        sh = (46, 30)
        hand = (44, 21)
    hip = pol(ankle, angle(ankle, sh), math.dist(ankle, sh) - TORSO)
    f.fig(hip, sh, hand, ankle, elbow=-1, knee=1, toe=-60, head=angle(hip, sh),
          hold=lambda f, w: (f.strap((40, 6), w), f.handle(w)))


@art('suspension-knee-tuck')
def _(f, t):
    f.floor(); f.pulley((100, 6))
    hand = (36, FLOOR - 1)
    sh = (37, hand[1] - UA - FA + 0.6)
    if t == 0:
        ankle = (96, 50)
        hip = pol(ankle, angle(ankle, sh), math.dist(ankle, sh) - TORSO)
        knee = 1
    else:
        hip = (58, 36)
        ankle = (64, 50)
        knee = 1
    f.fig(hip, sh, hand, ankle, elbow=-1, knee=knee, toe=0, head=angle(hip, sh), face=-1)
    f.strap((100, 6), (ankle[0] + 2, ankle[1]))


# ── calisthenics (11 Dec) ──
@art('pull-up')
def _(f, t):
    f.bar(4)
    hand = (60, 5)
    if t == 0:
        sh = (60, 5 + UA + FA - 0.5); hip = (61, sh[1] + TORSO); foot = (63, hip[1] + TH + SH - 0.6)
    else:
        sh = (60, 15); hip = (62, sh[1] + TORSO - 0.5); foot = (66, hip[1] + TH + SH - 0.8)
    f.fig(hip, sh, hand, foot, elbow=1, knee=1, toe=80, head=-90)


@art('chin-up')
def _(f, t):
    f.bar(4)
    hand = (62, 5)
    if t == 0:
        sh = (61, 5 + UA + FA - 0.5); hip = (60, sh[1] + TORSO)
    else:
        sh = (58, 14); hip = (56, sh[1] + TORSO)
    # knees bent, feet crossed behind
    foot = (hip[0] - 12, hip[1] + 22)
    f.fig(hip, sh, hand, foot, elbow=-1, knee=1, toe=120, head=-80)


@art('scapula-pull-up')
def _(f, t):
    f.bar(4)
    hand = (60, 5)
    sh = (60, 5 + UA + FA - 0.4) if t == 0 else (61, 5 + UA + FA - 3.2)
    hip = (sh[0] + (0 if t == 0 else 2), sh[1] + TORSO)
    foot = (hip[0] + 2, hip[1] + TH + SH - 0.6)
    f.fig(hip, sh, hand, foot, elbow=1, knee=1, toe=80, head=-90 if t == 0 else -100)
    f.arrow((76, 32), (76, 24)) if t else f.arrow((76, 24), (76, 32))


@art('inverted-row')
def _(f, t):
    f.floor()
    for x in (26, 54):
        f.line((x, 40), (x, FLOOR + 2), PROP, 3)
    f.bar(40, 22, 58)
    hand = (40, 41)
    ankle = (104, FLOOR - 2.2)
    sh = (40, 64) if t == 0 else (41, 48)
    hip = pol(ankle, angle(ankle, sh), math.dist(ankle, sh) - TORSO)
    f.fig(hip, sh, hand, ankle, elbow=1, knee=1, toe=-80, head=angle(hip, sh))


@art('hanging-leg-raise')
def _(f, t):
    f.bar(3)
    hand = (56, 4)
    sh = (56, 4 + UA + FA - 0.5)
    hip = (56, sh[1] + TORSO) if t == 0 else (54, sh[1] + TORSO - 1)
    foot = (57, hip[1] + TH + SH - 0.5) if t == 0 else (hip[0] + TH + SH - 0.6, hip[1] - 2)
    f.fig(hip, sh, hand, foot, elbow=1, knee=1, toe=90 if t == 0 else -20)


@art('dips')
def _(f, t):
    f.floor()
    for x in (44, 76):
        f.line((x, 46), (x, FLOOR + 2), PROP, 3)
    f.bar(46, 38, 82)
    hand = (63, 45)
    if t == 0:
        hip = (55, 43); sh = pol(hip, -84, TORSO)
    else:
        hip = (55, 57); sh = pol(hip, -62, TORSO)
    foot = (hip[0] - 12, hip[1] + 17)
    f.fig(hip, sh, hand, foot, elbow=-1, knee=-1, toe=200, head=angle(hip, sh) + 5)


@art('l-sit')
def _(f, t):
    f.floor()
    f.rect(34, 66, 16, 3, PROP, 1.2)
    for x in (37, 47):
        f.line((x, 69), (x, FLOOR + 2), EDGE, 2)
    hand = (42, 65)
    sh = (42, 65 - UA - FA + 0.6)
    hip = (43, sh[1] + TORSO)
    foot = (hip[0] + 12, hip[1] - 2) if t == 0 else (hip[0] + TH + SH - 0.6, hip[1] - 1)
    f.fig(hip, sh, hand, foot, elbow=1, knee=-1, toe=-20 if t == 0 else -10, head=-85)


@art('archer-push-up')
def _(f, t):
    f.floor()
    cx = 60
    hand_y = FLOOR - 1
    shp = (cx, hand_y - 20) if t == 0 else (cx - 8, hand_y - 9)
    for sgn in (-1, 1):
        e, w = ik(shp, (cx + sgn * 16, hand_y), UA, FA, sgn * -1)
        f.arm_seg(shp, e, w, NEAR)
    f.circle((shp[0], shp[1] + 3), HEAD_R + 1.1, BG)
    f.circle((shp[0], shp[1] + 3), HEAD_R, HEAD)


@art('pseudo-planche')
def _(f, t):
    f.floor()
    hand = (58, FLOOR - 1)
    sh = (48, hand[1] - 21) if t == 0 else (45, hand[1] - 10)
    hip, ankle = plank_line(sh, FLOOR - 2.2)
    f.fig(hip, sh, hand, ankle, elbow=-1, knee=1, toe=95, head=angle(hip, sh) - 4, face=-1)


@art('incline-push-up')
def _(f, t):
    f.chair(16, seat=60, w=18, back=None)
    pushup(f, t, hands_y=60, hand_x=27)


@art('knee-push-up')
def _(f, t):
    f.floor(); f.mat()
    hand = (38, FLOOR - 1)
    sh = (39, hand[1] - (UA + FA - 0.4 if t == 0 else 10.5))
    knee_y = FLOOR - 2.4
    a = math.degrees(math.asin(max(-1, min(1, (knee_y - sh[1]) / (TORSO + TH)))))
    hip = pol(sh, a, TORSO)
    knee = pol(sh, a, TORSO + TH)
    foot = (knee[0] + 9, knee[1] - 12)
    f.fig(hip, sh, hand, foot, elbow=1, knee=1, toe=60, head=angle(hip, sh) - 4, face=-1)


@art('wall-handstand')
def _(f, t):
    f.floor(); f.wall(100)
    if t == 0:
        hand = (62, FLOOR - 1); sh = (63, FLOOR - 1 - UA - FA + 1)
        foot = (99, 28)
        hip = pol(sh, angle(sh, foot), TORSO)
        f.fig(hip, sh, hand, foot, elbow=1, knee=1, toe=-90, head=angle(hip, sh), face=-1)
    else:
        hand = (88, FLOOR - 1); sh = (89, FLOOR - 1 - UA - FA + 0.6)
        hip = (92, sh[1] - TORSO)
        foot = (98, hip[1] - 20)
        f.fig(hip, sh, hand, foot, elbow=1, knee=-1, toe=-70, head=90, face=-1)


@art('pistol-squat')
def _(f, t):
    f.floor()
    ankle = (60, FLOOR - 2.2)
    if t == 0:
        hip = (58, STAND_HIP_Y); sh = (59, hip[1] - TORSO)
        free = (74, FLOOR - 12)
        hand = (sh[0] + 4, sh[1] + 23)
    else:
        hip = (48, 60); sh = pol(hip, -58, TORSO)
        free = pol(hip, -4, TH + SH - 0.6)
        hand = (sh[0] + 23, sh[1] + 2)
    f.fig(hip, sh, hand, free, foot2=ankle, elbow=-1, knee=-1, knee2=-1, toe=-10, toe2=0)


@art('jump-squat')
def _(f, t):
    f.floor()
    if t == 0:
        hip = (47, 54); sh = pol(hip, -60, TORSO)
        ankle = (60, FLOOR - 2.2)
        hand = pol(sh, 115, UA + FA - 2)
        f.fig(hip, sh, hand, ankle, elbow=1, knee=-1, toe=0)
    else:
        lift = 8
        hip = (58, STAND_HIP_Y - lift); sh = (60, hip[1] - TORSO)
        ankle = (60, FLOOR - 2.2 - lift)
        hand = pol(sh, 125, UA + FA - 1)  # arms swung back
        f.fig(hip, sh, hand, ankle, foot2=(57, FLOOR - 2.6 - lift), elbow=1, knee=-1, toe=55, toe2=60)
        f.line((48, FLOOR + 0.4), (72, FLOOR + 0.4), EDGE, 0.8)


@art('step-up')
def _(f, t):
    f.floor()
    top = 68
    f.rect(64, top, 30, FLOOR + 2.4 - top, PROP, 1.5)
    if t == 0:
        hip = (52, STAND_HIP_Y + 1); sh = (54, hip[1] - TORSO)
        f.fig(hip, sh, (sh[0] + 2, sh[1] + 23), (70, top - 2.2), foot2=(48, FLOOR - 2.2), elbow=1, knee=-1, knee2=-1)
    else:
        hip = (76, top - 2.2 - TH - SH + 0.4); sh = (77, hip[1] - TORSO)
        f.fig(hip, sh, (sh[0] + 2, sh[1] + 23), (78, top - 2.2), foot2=(73, top - 2.2), elbow=1, knee=-1)


@art('glute-bridge')
def _(f, t):
    f.floor(); f.mat()
    sh = (34, FLOOR - 4)
    foot = (78, FLOOR - 2.2)
    hip = (56, FLOOR - 3.8) if t == 0 else pol(sh, -21, TORSO)
    f.fig(hip, sh, (sh[0] + UA + FA - 1, FLOOR - 2.4), foot, foot2=(80, FLOOR - 2.2),
          elbow=1, knee=-1, toe=0, head=185)


@art('nordic-curl')
def _(f, t):
    f.floor(); f.mat()
    knee = (64, FLOOR - 2.4)
    foot = (knee[0] + SH - 0.4, FLOOR - 2.6)
    f.rect(72, 61, 30, 7, PROP, 1.5)
    if t == 0:
        hip = (knee[0], knee[1] - TH + 0.3); sh = (hip[0] - 1, hip[1] - TORSO)
        hand = (sh[0] - 3, sh[1] + 15)
    else:
        hip = pol(knee, -152, TH - 0.3); sh = pol(hip, -152, TORSO)
        hand = (sh[0] - 6, FLOOR - 1.4)
    f.fig(hip, sh, hand, foot, elbow=-1, knee=-1, toe=-20, head=angle(hip, sh))


@art('plank')
def _(f, t):
    f.floor(); f.mat()
    sh = (36, FLOOR - 1.5 - UA)
    hand = (sh[0] - 11, FLOOR - 1.4)
    if t == 1:
        hip, ankle = plank_line(sh, FLOOR - 2.2)
        f.fig(hip, sh, hand, ankle, elbow=-1, knee=1, toe=95, head=angle(hip, sh) - 4, face=-1)
    else:
        knee_y = FLOOR - 2.4
        a = math.degrees(math.asin(max(-1, min(1, (knee_y - sh[1]) / (TORSO + TH)))))
        hip = pol(sh, a, TORSO)
        knee = pol(sh, a, TORSO + TH)
        f.fig(hip, sh, hand, (knee[0] + 8, knee[1] - 12), elbow=-1, knee=1, toe=60, head=angle(hip, sh) - 4, face=-1)


@art('hollow-body')
def _(f, t):
    f.floor(); f.mat()
    base = FLOOR - 2.4
    if t == 0:
        hip = (62, base - 1); sh = (39, base - 1.5)
        hand = (sh[0] - 22, base - 1); foot = (hip[0] + TH + SH - 0.6, base)
        f.fig(hip, sh, hand, foot, elbow=1, knee=1, toe=-90, head=180)
    else:
        hip = (62, base - 1.5); sh = pol(hip, 200, TORSO)
        hand = pol(sh, 196, UA + FA - 0.6); foot = pol(hip, -16, TH + SH - 0.6)
        f.fig(hip, sh, hand, foot, elbow=1, knee=1, toe=-100, head=203)


@art('mountain-climber')
def _(f, t):
    f.floor()
    hand = (38, FLOOR - 1)
    sh = (39, hand[1] - UA - FA + 0.4)
    hip, ankle = plank_line(sh, FLOOR - 2.2)
    if t == 0:
        f.fig(hip, sh, hand, ankle, elbow=1, knee=1, toe=95, head=angle(hip, sh) - 4, face=-1)
    else:
        f.fig(hip, sh, hand, (sh[0] + 14, FLOOR - 8), foot2=ankle, elbow=1, knee=1, knee2=1,
              toe=60, toe2=95, head=angle(hip, sh) - 4, face=-1)


@art('burpee')
def _(f, t):
    f.floor()
    if t == 1:
        hand = (38, FLOOR - 1)
        sh = (39, hand[1] - UA - FA + 0.4)
        hip, ankle = plank_line(sh, FLOOR - 2.2)
        f.fig(hip, sh, hand, ankle, elbow=1, knee=1, toe=95, head=angle(hip, sh) - 4, face=-1)
    else:
        # down into a squat, hands on the floor
        ankle = (66, FLOOR - 2.2)
        hip = (60, 56); sh = pol(hip, -150, TORSO)
        f.fig(hip, sh, (sh[0] + 2, FLOOR - 1), ankle, elbow=1, knee=-1, toe=180, head=angle(hip, sh) + 20, face=-1)


# ═══ catalogue ═════════════════════════════════════════════════════════════════
# id: (name, group, where, art, darebee slug or None, steps)
CAT = {}


def ex(id, name, group, where, art_key, steps, darebee=None, kit=None):
    """where: home (no kit, maybe a chair or table), bar (pull-up or dip bars), gym."""
    assert art_key in ART, art_key
    assert where in ('home', 'bar', 'gym'), where
    CAT[id] = dict(id=id, name=name, group=group, where=where, art=art_key, steps=steps, darebee=darebee)
    if kit: CAT[id]['kit'] = kit


# Steps are written for this app. Short, one action per step.
ex('push-ups', 'Push-ups', 'Chest', 'home', 'push-up', [
    'Hands on the floor just wider than your shoulders, body in a straight line from head to heels.',
    'Bend your elbows and lower your chest until it is a fist above the floor. Elbows at about 45 degrees to your body.',
    'Push the floor away until your arms are straight. Keep your hips in line the whole time.'], 'push-ups')
ex('push-ups-wide', 'Wide push-ups', 'Chest', 'home', 'push-up-wide', [
    'Hands about one and a half shoulder-widths apart, body straight.',
    'Lower slowly, taking 3 seconds, until your chest nearly touches the floor.',
    'Push back up. Squeeze your chest at the top.'], 'push-ups')
ex('push-ups-diamond', 'Diamond push-ups', 'Arms', 'home', 'push-up-diamond', [
    'Hands together under your chest, thumbs and first fingers touching in a diamond.',
    'Lower your chest to your hands, keeping your elbows close to your sides.',
    'Push back up by straightening your arms. This works the triceps hardest.'])
ex('push-ups-decline', 'Decline push-ups', 'Chest', 'home', 'push-up-decline', [
    'Feet up on a chair or sofa, hands on the floor just wider than your shoulders.',
    'Lower your chest towards the floor, keeping your body straight.',
    'Push back up. The higher your feet, the more it works your upper chest and shoulders.'])
ex('pike-push-ups', 'Pike push-ups', 'Shoulders', 'home', 'pike-push-up', [
    'Feet on a chair, hands on the floor, hips high so your body makes an upside-down V.',
    'Bend your elbows and lower the top of your head towards the floor in front of your hands.',
    'Press back up until your arms are straight. Keep your hips high.'])
ex('side-plank', 'Side plank', 'Core', 'home', 'plank-side', [
    'Lie on your side with your elbow under your shoulder and your legs straight and stacked.',
    'Lift your hips until your body is a straight line from head to feet.',
    'Hold. Do not let your hips sag. Then switch sides.'])
ex('squat', 'Bodyweight squat', 'Legs', 'home', 'squat', [
    'Feet shoulder-width apart, toes turned out slightly.',
    'Sit back and down, taking 3 seconds, until your thighs are parallel to the floor. Arms forward for balance.',
    'Stand up by pushing through your whole foot. Knees follow your toes.'], 'squats')
ex('goblet-squat', 'Goblet squat', 'Legs', 'gym', 'goblet-squat', [
    'Hold a dumbbell upright against your chest, feet shoulder-width apart.',
    'Squat down between your knees, keeping your chest up and elbows inside your knees.',
    'Drive back up through your heels.'])
ex('smith-squat', 'Smith machine squat', 'Legs', 'gym', 'smith-squat', [
    'Set the bar at shoulder height. Step under it so it rests across your upper back.',
    'Unhook the bar and squat down until your thighs are parallel to the floor.',
    'Push back up. Re-hook the bar by twisting your wrists when you finish.'])
ex('wall-sit', 'Wall sit', 'Legs', 'home', 'wall-sit', [
    'Back flat against a wall, feet about 60 cm out from it.',
    'Slide down until your thighs are parallel to the floor and your knees are over your ankles.',
    'Hold. Do not rest your hands on your legs.'])
ex('reverse-lunge', 'Reverse lunge', 'Legs', 'home', 'lunge-reverse', [
    'Stand tall with your feet hip-width apart.',
    'Step one foot back and lower until both knees are bent to about 90 degrees.',
    'Push through your front heel to stand back up. Alternate legs.'], 'reverse-lunges')
ex('walking-lunge', 'Dumbbell walking lunge', 'Legs', 'gym', 'lunge-walking', [
    'Hold a dumbbell in each hand by your sides.',
    'Step forward and lower until your back knee nearly touches the floor.',
    'Push up and bring your back foot through into the next step.'])
ex('split-squat', 'Bulgarian split squat', 'Legs', 'home', 'split-squat', [
    'Stand a big step in front of the sofa and rest the top of your back foot on it.',
    'Lower straight down until your front thigh is parallel to the floor.',
    'Push up through your front heel. Do all reps, then switch legs.'])
ex('rdl', 'Dumbbell Romanian deadlift', 'Legs', 'gym', 'rdl', [
    'Stand with a dumbbell in each hand in front of your thighs, knees slightly bent.',
    'Push your hips back and slide the weights down your legs, back flat, until you feel your hamstrings stretch.',
    'Squeeze your glutes and push your hips forward to stand up.'])
ex('rdl-single', 'Single-leg Romanian deadlift', 'Legs', 'home', 'rdl-single', [
    'Stand on one leg with a soft knee.',
    'Hinge forward, letting your free leg rise behind you, until your body is almost parallel to the floor.',
    'Come back up slowly. Keep your hips level the whole time.'])
ex('superman', 'Superman hold', 'Back', 'home', 'superman', [
    'Lie face down with your arms stretched out in front.',
    'Lift your arms, chest and legs off the floor at the same time.',
    'Hold, squeezing your lower back and glutes, then lower.'], 'superman-hold')
ex('prone-y', 'Prone Y-raise', 'Shoulders', 'home', 'prone-y', [
    'Lie face down, arms stretched above your head in a Y, thumbs up.',
    'Squeeze your shoulder blades down and back and lift your arms off the floor.',
    'Hold for a second, then lower slowly.'])
ex('prone-t', 'Prone T-raise', 'Back', 'home', 'prone-t', [
    'Lie face down with your arms straight out to the sides in a T, thumbs up.',
    'Squeeze your shoulder blades together and lift your arms off the floor.',
    'Hold for a second, then lower slowly.'])
ex('prone-w', 'Prone W-raise', 'Shoulders', 'home', 'prone-w', [
    'Lie face down with your elbows bent and tucked by your sides, arms in a W.',
    'Squeeze your shoulder blades together and lift your elbows and hands.',
    'Hold for a second, then lower slowly.'])
ex('snow-angel', 'Reverse snow angel', 'Back', 'home', 'snow-angel', [
    'Lie face down with your arms by your sides, hands just off the floor.',
    'Keeping your arms straight and off the floor, sweep them out and up over your head.',
    'Sweep them back down. Move slowly and keep your shoulder blades squeezed.'])
ex('crunch', 'Crunch', 'Core', 'home', 'crunch', [
    'Lie on your back with your knees bent and feet flat, fingertips by your ears.',
    'Curl your shoulders off the floor by squeezing your abs. Keep your lower back down.',
    'Lower slowly, taking 2 to 3 seconds.'], 'crunches')
ex('reverse-crunch', 'Reverse crunch', 'Core', 'home', 'reverse-crunch', [
    'Lie on your back, knees bent and lifted, arms by your sides.',
    'Curl your hips off the floor, bringing your knees towards your chest.',
    'Lower your hips slowly without swinging.'], 'reverse-crunches')
ex('leg-raise', 'Lying leg raise', 'Core', 'home', 'leg-raise', [
    'Lie on your back with your legs straight and your lower back pressed into the floor.',
    'Raise your legs until they point at the ceiling.',
    'Lower slowly, stopping just before your heels touch the floor.'], 'leg-raises')
ex('leg-raise-bench', 'Lying leg raise on a bench', 'Core', 'gym', 'leg-raise-bench', [
    'Lie on a bench and hold its sides behind your head.',
    'Keeping your legs straight, raise them until they point at the ceiling.',
    'Lower slowly until they are level with the bench.'], 'leg-raises')
ex('side-leg-raise', 'Side-lying leg raise', 'Legs', 'home', 'side-leg-raise', [
    'Lie on your side with your legs straight and stacked, head on your lower arm.',
    'Lift your top leg as high as you can without rolling back, toes forward.',
    'Pause, lower slowly, then switch sides.'], 'side-leg-raises')
ex('glute-bridge-single', 'Single-leg glute bridge', 'Legs', 'home', 'glute-bridge-single', [
    'Lie on your back, one foot flat on the floor close to your bum, the other leg straight.',
    'Push through the heel of the planted foot and lift your hips until your body is straight from shoulders to knee.',
    'Keep the raised leg in line with your thigh, pause and squeeze, then lower slowly.'], 'single-leg-bridges')
ex('bicep-curl', 'Bicep curl', 'Arms', 'gym', 'curl', [
    'Stand holding dumbbells at your sides, palms forward.',
    'Curl the weights up to your shoulders, keeping your elbows by your sides.',
    'Lower slowly all the way down.'])
ex('hammer-curl', 'Hammer curl', 'Arms', 'gym', 'hammer-curl', [
    'Stand holding dumbbells at your sides, palms facing in.',
    'Curl them up keeping your palms facing each other.',
    'Lower slowly. Do not swing your body.'])
ex('overhead-triceps', 'Overhead tricep extension', 'Arms', 'gym', 'overhead-triceps', [
    'Hold one dumbbell overhead with both hands.',
    'Bend your elbows to lower it behind your head. Keep your elbows pointing up.',
    'Straighten your arms to lift it back up.'], 'tricep-extensions')
ex('arnold-press', 'Arnold press', 'Shoulders', 'gym', 'arnold-press', [
    'Sit holding dumbbells in front of your shoulders, palms facing you.',
    'Press up, turning your palms to face forward as you go.',
    'Lower and turn them back. One smooth movement.'])
ex('calf-raise', 'Standing calf raise', 'Legs', 'gym', 'calf-raise', [
    'Stand holding dumbbells at your sides.',
    'Rise onto the balls of your feet as high as you can.',
    'Pause, then lower slowly.'], 'calf-raises')
ex('calf-raise-single', 'Single-leg calf raise', 'Legs', 'home', 'calf-raise-single', [
    'Stand on one foot on a step, heel hanging off, a hand on the wall.',
    'Rise as high as you can on that foot.',
    'Lower slowly until your heel is below the step.'], 'calf-raises')
ex('lateral-raise', 'Cable lateral raise', 'Shoulders', 'gym', 'lateral-raise', [
    'Stand side-on to a low cable, handle in the far hand.',
    'Raise your arm out to the side to shoulder height, elbow soft.',
    'Lower slowly. Do all reps, then switch sides.'])
ex('cable-fly', 'Low-to-high cable fly', 'Chest', 'gym', 'cable-fly', [
    'Set both cables low. Take a handle in each hand and step forward.',
    'With a slight bend in your elbows, sweep your hands up and together in front of your face.',
    'Lower back down under control.'])
ex('pec-deck', 'Pec deck', 'Chest', 'gym', 'pec-deck', [
    'Sit with your back flat on the pad, forearms or hands on the handles.',
    'Bring the handles together in front of your chest.',
    'Let them open slowly until you feel a stretch.'])
ex('rear-delt-fly', 'Rear delt fly machine', 'Shoulders', 'gym', 'rear-delt-fly', [
    'Sit facing the pad, arms straight in front holding the handles.',
    'Pull your arms out and back in a wide arc.',
    'Return slowly. Keep your shoulders down.'])
ex('abductor', 'Hip abductor / adductor', 'Legs', 'gym', 'abductor', [
    'Sit in the machine with the pads on the outside (abductor) or inside (adductor) of your knees.',
    'Push your knees apart (abductor) or squeeze them together (adductor).',
    'Return slowly.'])
ex('pallof-press', 'Pallof press', 'Core', 'gym', 'pallof', [
    'Stand side-on to a cable at chest height, handle at your chest in both hands.',
    'Press it straight out in front. Do not let the cable twist you.',
    'Bring it back to your chest. Then switch sides.'])
ex('face-pull', 'Cable face pull', 'Shoulders', 'gym', 'face-pull', [
    'Set a rope at face height. Hold the ends with palms facing in.',
    'Pull the rope towards your face, elbows high and wide.',
    'Squeeze your upper back, then return slowly.'])
ex('chest-press', 'Converging chest press', 'Chest', 'gym', 'chest-press', [
    'Adjust the seat so the handles are level with the middle of your chest.',
    'Press the handles forward until your arms are almost straight.',
    'Return slowly without letting the weights touch.'])
ex('shoulder-press', 'Shoulder press machine', 'Shoulders', 'gym', 'shoulder-press', [
    'Adjust the seat so the handles are just above your shoulders.',
    'Press straight up until your arms are almost straight.',
    'Lower slowly to shoulder height.'])
ex('seated-row', 'Seated row', 'Back', 'gym', 'seated-row', [
    'Sit with your feet on the plates and a slight bend in your knees, arms out holding the handle.',
    'Pull the handle to your stomach, squeezing your shoulder blades together.',
    'Let your arms straighten slowly. Keep your back straight.'])
ex('leg-extension', 'Leg extension', 'Legs', 'gym', 'leg-extension', [
    'Sit with the pad on the front of your ankles and your knees at the edge of the seat.',
    'Straighten your legs to lift the pad.',
    'Lower slowly.'])
ex('leg-curl', 'Leg curl', 'Legs', 'gym', 'leg-curl', [
    'Sit with the pad behind your ankles and the thigh pad holding your legs down.',
    'Bend your knees to pull the pad down and under.',
    'Let it rise slowly.'])
ex('leg-press', 'Leg press', 'Legs', 'gym', 'leg-press', [
    'Sit with your back flat and feet shoulder-width on the plate.',
    'Release the safety and lower the plate until your knees are at about 90 degrees.',
    'Push back up without locking your knees.'])
ex('dip-machine', 'Seated dip', 'Arms', 'gym', 'dip-machine', [
    'Sit with your back on the pad and hold the handles by your sides.',
    'Push the handles down until your arms are straight.',
    'Let them rise slowly.'])
ex('triceps-machine', 'Triceps extension machine', 'Arms', 'gym', 'triceps-machine', [
    'Sit with your upper arms on the pad, holding the handles.',
    'Straighten your arms to push the handles down and out.',
    'Return slowly.'])
ex('incline-press', 'Incline dumbbell press', 'Chest', 'gym', 'incline-press', [
    'Set the bench to about 30 degrees. Sit back with a dumbbell at each shoulder.',
    'Press the weights up over your chest.',
    'Lower slowly until they are level with your chest.'])
ex('one-arm-row', 'Single-arm dumbbell row', 'Back', 'gym', 'one-arm-row', [
    'One knee and one hand on a bench, back flat, dumbbell hanging in the other hand.',
    'Pull the dumbbell up to your hip, elbow close to your side.',
    'Lower it slowly.'])
ex('chair-dips', 'Chair dips', 'Arms', 'home', 'bench-dip', [
    'Sit on the edge of a sturdy chair, hands next to your hips, and slide your bum off.',
    'Bend your elbows to lower your body until your upper arms are level with the floor.',
    'Push back up. Keep your back close to the chair.'])
ex('bodyweight-triceps', 'Bodyweight tricep extension', 'Arms', 'home', 'bodyweight-triceps', [
    'Hands on the edge of a chair or table, body straight like a push-up.',
    'Bend only your elbows to lower your forehead towards your hands.',
    'Straighten your arms to push back up.'], 'tricep-extensions')
ex('table-row', 'Under-table row, palms up', 'Arms', 'home', 'table-row', [
    'Lie under a sturdy table and hold its edge with your palms facing you, hands shoulder-width apart.',
    'Keep your body straight from heels to head and pull your chest up to the table, elbows close to your sides.',
    'Lower slowly until your arms are straight. Bend your knees to make it easier.'])
ex('hanging-knee-raise', 'Hanging knee raise', 'Core', 'bar', 'hanging-knee-raise', [
    'Hang from a bar with your arms straight.',
    'Bring your knees up towards your chest without swinging.',
    'Lower them slowly.'])
ex('assisted-pull-up', 'Assisted pull-up', 'Back', 'gym', 'assisted-pull-up', [
    'Kneel on the pad and hold the handles above you, palms facing away.',
    'Pull yourself up until your chin is over the handles.',
    'Lower slowly until your arms are straight.'])
ex('suspension-row', 'Suspension trainer row', 'Back', 'gym', 'suspension-row', [
    'Hold the handles and lean back with straight arms, body in a straight line.',
    'Pull your chest up to the handles, squeezing your shoulder blades.',
    'Lower slowly. Walk your feet forward to make it harder.'])
ex('suspension-knee-tuck', 'Suspension trainer knee tuck', 'Core', 'gym', 'suspension-knee-tuck', [
    'Feet in the straps, hands on the floor in a push-up position.',
    'Pull your knees in towards your chest.',
    'Push your legs back out straight.'])

# ── calisthenics (11 Dec) ──
ex('pull-up', 'Pull-up', 'Back', 'bar', 'pull-up', [
    'Hang from the bar, hands just wider than your shoulders, palms facing away.',
    'Pull your shoulders down, then pull until your chin is over the bar. Keep your legs still.',
    'Lower all the way to straight arms, taking 2 seconds.'], kit='Pull-up bar')
ex('chin-up', 'Chin-up', 'Arms', 'bar', 'chin-up', [
    'Hang from the bar, hands shoulder-width apart, palms facing you.',
    'Pull your elbows down to your sides until your chin is over the bar.',
    'Lower slowly to straight arms. This works the biceps more than a pull-up.'], kit='Pull-up bar')
ex('scapula-pull-up', 'Scapula pull-up', 'Back', 'bar', 'scapula-pull-up', [
    'Hang from the bar with straight arms and relaxed shoulders, up by your ears.',
    'Without bending your elbows, pull your shoulders down away from your ears. Your body rises a few centimetres.',
    'Hold for a second, then let your shoulders rise again slowly.'], kit='Pull-up bar')
ex('inverted-row', 'Inverted row', 'Back', 'bar', 'inverted-row', [
    'Lie under a bar at hip height and hold it, hands just wider than your shoulders.',
    'Heels on the floor, body straight from head to heels.',
    'Pull your chest to the bar, squeezing your shoulder blades together. Lower slowly.'],
   kit='Low bar or a sturdy table')
ex('hanging-leg-raise', 'Hanging leg raise', 'Core', 'bar', 'hanging-leg-raise', [
    'Hang from the bar with straight arms, legs together.',
    'Keep your legs straight and raise them until they are level with your hips.',
    'Lower them slowly, without swinging.'], kit='Pull-up bar')
ex('dips', 'Parallel bar dips', 'Chest', 'bar', 'dips', [
    'Hold the bars and jump up to straight arms. Bend your knees and cross your feet behind you.',
    'Lean forward a little and lower until your shoulders are just below your elbows.',
    'Push back up to straight arms.'], kit='Dip bars')
ex('l-sit', 'L-sit', 'Core', 'bar', 'l-sit', [
    'Hands on parallettes or two chairs, arms straight, shoulders pushed down.',
    'Lift your hips and tuck your knees to your chest. Hold this first.',
    'When the tuck is easy, push your legs out straight in front, level with your hips.'],
   kit='Parallettes, or two chairs')
ex('archer-push-up', 'Archer push-up', 'Chest', 'home', 'archer-push-up', [
    'Push-up position with your hands about twice shoulder-width apart.',
    'Lower towards one hand, bending that arm. Keep the other arm straight.',
    'Push back up to the middle, then lower to the other side.'])
ex('pseudo-planche', 'Pseudo planche push-up', 'Shoulders', 'home', 'pseudo-planche', [
    'Push-up position with your hands by your waist, fingers turned out.',
    'Lean forward so your shoulders are well in front of your hands.',
    'Lower your chest while keeping the lean, then push back up.'])
ex('incline-push-up', 'Incline push-up', 'Chest', 'home', 'incline-push-up', [
    'Hands on a step, low table or sofa edge, body straight from head to heels.',
    'Lower your chest to the edge.',
    'Push back up. The lower the surface, the harder it gets.'])
ex('knee-push-up', 'Knee push-up', 'Chest', 'home', 'knee-push-up', [
    'Hands on the floor just wider than your shoulders, knees on the mat.',
    'Body straight from your head to your knees.',
    'Lower your chest to a fist above the floor, then push back up.'])
ex('wall-handstand', 'Wall handstand', 'Shoulders', 'home', 'wall-handstand', [
    'Start in a push-up position with your feet against a wall.',
    'Walk your feet up the wall and your hands closer to it, a little at a time.',
    'Hold with your chest facing the wall and your body straight. Walk back down the same way.'])
ex('pistol-squat', 'Pistol squat', 'Legs', 'home', 'pistol-squat', [
    'Stand on one leg with the other leg held off the floor in front.',
    'Sit down on the standing leg as low as you can, arms forward, the free leg straight out.',
    'Stand back up without the free foot touching down. Start by sitting down to a chair.'])
ex('jump-squat', 'Jump squat', 'Legs', 'home', 'jump-squat', [
    'Squat down with your thighs near parallel, arms back.',
    'Jump straight up as high as you can, swinging your arms.',
    'Land softly on the balls of your feet and go straight into the next squat.'])
ex('step-up', 'Step-up', 'Legs', 'home', 'step-up', [
    'Stand facing a step or a sturdy low box and put one whole foot on it.',
    'Push through that foot to stand up on the step. Do not push off the back foot.',
    'Step down slowly with the same leg leading. Do all reps, then switch.'])
ex('glute-bridge', 'Glute bridge', 'Legs', 'home', 'glute-bridge', [
    'Lie on your back, knees bent, feet flat and hip-width apart.',
    'Push through your heels and lift your hips until your body is straight from knees to shoulders.',
    'Squeeze for a second at the top, then lower.'])
ex('nordic-curl', 'Nordic curl', 'Legs', 'home', 'nordic-curl', [
    'Kneel on a mat with your heels hooked under a sofa or held by someone.',
    'Keep your body straight from knees to head and lower forwards as slowly as you can.',
    'Catch yourself with your hands, push back up a little, and use your hamstrings to return.'],
   kit='Something to hook your heels under')
ex('plank', 'Plank', 'Core', 'home', 'plank', [
    'Forearms on the floor, elbows under your shoulders.',
    'Lift your knees so your body is straight from head to heels.',
    'Hold. Squeeze your glutes and do not let your hips sag. Start on your knees if needed.'])
ex('hollow-body', 'Hollow body hold', 'Core', 'home', 'hollow-body', [
    'Lie on your back, arms overhead, legs straight.',
    'Press your lower back into the floor and lift your shoulders and legs a few centimetres.',
    'Hold. If your back lifts off the floor, bend your knees or bring your arms down by your sides.'])
ex('mountain-climber', 'Mountain climbers', 'Core', 'home', 'mountain-climber', [
    'Start at the top of a push-up, body straight.',
    'Drive one knee towards your chest, then switch legs quickly.',
    'Keep your hips low and your hands still.'])
ex('burpee', 'Burpee', 'Legs', 'home', 'burpee', [
    'From standing, squat down and put your hands on the floor.',
    'Jump your feet back to a push-up position.',
    'Jump your feet back in and jump up with your arms overhead.'])

# Easier / harder versions, shown on each exercise as a ladder.
PROGRESSIONS = [
    ['incline-push-up', 'knee-push-up', 'push-ups', 'push-ups-decline', 'pseudo-planche', 'archer-push-up'],
    ['push-ups', 'push-ups-diamond'],
    ['push-ups', 'push-ups-wide'],
    ['pike-push-ups', 'wall-handstand'],
    ['chair-dips', 'dips'],
    ['superman', 'table-row', 'inverted-row', 'scapula-pull-up', 'chin-up', 'pull-up'],
    ['squat', 'reverse-lunge', 'split-squat', 'pistol-squat'],
    ['squat', 'jump-squat'],
    ['squat', 'step-up'],
    ['glute-bridge', 'glute-bridge-single', 'nordic-curl'],
    ['plank', 'hollow-body'],
    ['crunch', 'leg-raise', 'hanging-knee-raise', 'hanging-leg-raise'],
    ['hanging-knee-raise', 'l-sit'],
    ['mountain-climber', 'burpee'],
]
for chain in PROGRESSIONS:
    for i, id in enumerate(chain):
        assert id in CAT, id
        e = CAT[id]
        if i > 0 and chain[i - 1] not in e.setdefault('easier', []): e['easier'].append(chain[i - 1])
        if i + 1 < len(chain) and chain[i + 1] not in e.setdefault('harder', []): e['harder'].append(chain[i + 1])
for e in CAT.values():
    for k in ('easier', 'harder'):
        if k in e and not e[k]: del e[k]

# Rota exercise names -> catalogue id
ROTA = {
    'Assisted pull-up': 'assisted-pull-up', 'Bicep curl': 'bicep-curl',
    'Bodyweight tricep extension (hands on a chair)': 'bodyweight-triceps',
    'Bulgarian split squat (back foot on the sofa)': 'split-squat', 'Cable crunch': 'crunch',
    'Cable face pull': 'face-pull', 'Cable lateral raise': 'lateral-raise', 'Chair dips': 'chair-dips',
    'Converging chest press': 'chest-press', 'Crunches on a mat': 'crunch',
    'Decline push-ups (feet on a chair)': 'push-ups-decline', 'Diamond push-ups': 'push-ups-diamond',
    'Dumbbell Arnold press': 'arnold-press', 'Dumbbell Romanian deadlift': 'rdl',
    'Dumbbell goblet squat': 'goblet-squat', 'Dumbbell hammer curl': 'hammer-curl',
    'Dumbbell walking lunges': 'walking-lunge', 'Goblet squat': 'goblet-squat',
    'Hanging knee raise': 'hanging-knee-raise', 'Hip abductor + adductor': 'abductor',
    'Incline dumbbell press': 'incline-press', 'Leg curl': 'leg-curl', 'Leg extension': 'leg-extension',
    'Leg press': 'leg-press', 'Low-to-high cable fly': 'cable-fly', 'Lying leg raise on a bench': 'leg-raise-bench',
    'Lying leg raises': 'leg-raise', 'Overhead dumbbell tricep extension': 'overhead-triceps',
    'Pallof press': 'pallof-press', 'Pec deck': 'pec-deck', 'Pike push-ups, feet raised': 'pike-push-ups',
    'Prone T-raises': 'prone-t', 'Prone W-raises': 'prone-w', 'Prone Y-raises': 'prone-y',
    'Push-ups': 'push-ups', 'Push-ups, 2s squeeze at the top': 'push-ups', 'Rear delt / pec fly': 'rear-delt-fly',
    'Reverse crunch': 'reverse-crunch', 'Reverse lunges': 'reverse-lunge', 'Reverse snow angels': 'snow-angel',
    'Seated dip': 'dip-machine', 'Seated row': 'seated-row', 'Shoulder press machine': 'shoulder-press',
    'Side plank': 'side-plank', 'Side-lying leg raises': 'side-leg-raise', 'Single-arm dumbbell row': 'one-arm-row',
    'Single-leg Romanian deadlift': 'rdl-single', 'Single-leg calf raise': 'calf-raise-single',
    'Slow crunches': 'crunch', 'Slow squats (3s down)': 'squat', 'Smith squat': 'smith-squat',
    'Standing dumbbell calf raise': 'calf-raise', 'Superman hold': 'superman',
    'Suspension trainer knee tuck': 'suspension-knee-tuck', 'Suspension trainer row': 'suspension-row',
    'Under-table row, palms up': 'table-row',
    'Single-leg glute bridge': 'glute-bridge-single', 'Triceps extension': 'triceps-machine',
    'Wall sit': 'wall-sit', 'Wide push-ups, slow (3s down)': 'push-ups-wide',
}

COLOURS = ['#D2DBE3', '#66727D', '#262C33', '#46505A', '#93A6B7', '#D2DBE3', '#15181C']


def frames(key):
    out = []
    for t in (0, 1):
        f = F()
        ART[key](f, t)
        out.append(f.ops)
    return out


def capsule_path(o):
    """SVG path for op 4: tapered capsule from (x1,y1,r1) to (x2,y2,r2)."""
    x1, y1, x2, y2, r1, r2 = o[1:7]
    L = math.hypot(x2 - x1, y2 - y1) or 0.01
    nx, ny = -(y2 - y1) / L, (x2 - x1) / L
    f = lambda v: f'{v:.1f}'
    return (f'M{f(x1 + nx * r1)},{f(y1 + ny * r1)} L{f(x2 + nx * r2)},{f(y2 + ny * r2)} '
            f'A{r2},{r2} 0 0 0 {f(x2 - nx * r2)},{f(y2 - ny * r2)} '
            f'L{f(x1 - nx * r1)},{f(y1 - ny * r1)} A{r1},{r1} 0 0 0 {f(x1 + nx * r1)},{f(y1 + ny * r1)}Z')


def to_svg(ops):
    s = [f'<svg viewBox="0 0 {W} {H}" xmlns="http://www.w3.org/2000/svg">']
    for o in ops:
        if o[0] == 0:
            s.append(f'<line x1="{o[1]}" y1="{o[2]}" x2="{o[3]}" y2="{o[4]}" stroke="{COLOURS[o[5]]}" stroke-width="{o[6]}" stroke-linecap="round"/>')
        elif o[0] == 1:
            s.append(f'<circle cx="{o[1]}" cy="{o[2]}" r="{o[3]}" fill="{COLOURS[o[4]]}"/>')
        elif o[0] == 2:
            s.append(f'<rect x="{o[1]}" y="{o[2]}" width="{o[3]}" height="{o[4]}" rx="{o[5]}" fill="{COLOURS[o[6]]}"/>')
        elif o[0] == 4:
            s.append(f'<path d="{capsule_path(o)}" fill="{COLOURS[o[7]]}"/>')
        else:
            pts = ' '.join(f'{o[i]},{o[i + 1]}' for i in range(2, len(o), 2))
            s.append(f'<polygon points="{pts}" fill="{COLOURS[o[1]]}" stroke="{COLOURS[o[1]]}" stroke-width="0.4" stroke-linejoin="round"/>')
    s.append('</svg>')
    return ''.join(s)


def preview(path):
    cards = []
    for id, e in CAT.items():
        fr = frames(e['art'])
        cards.append(f'<div class="c"><div class="n">{e["name"]} <i>{e["art"]}</i></div>{to_svg(fr[0])}{to_svg(fr[1])}</div>')
    Path(path).write_text(
        '<html><body style="background:#0A0B0D;color:#ccc;font:12px sans-serif;margin:8px">'
        '<style>.c{display:inline-block;margin:4px;background:#111316;padding:6px;border-radius:8px}'
        'svg{width:210px;height:147px;margin:1px;background:#15181C;border-radius:6px} i{color:#666}</style>'
        + ''.join(cards) + '</body></html>')


def write_outputs():
    art_used = sorted({e['art'] for e in CAT.values()})
    data = {
        'exercises': list(CAT.values()),
        'rota': ROTA,
        'art': {k: frames(k) for k in art_used},
    }
    blob = json.dumps(data, separators=(',', ':'))
    # Dart: the JSON as a raw string, parsed once at startup.
    dart = ('// GENERATED by tool/exercise_art.py. Do not edit by hand.\n'
            '// ignore_for_file: lines_longer_than_80_chars\n'
            "const exerciseCatalogJson = r'''" + blob + "''';\n")
    (ROOT / 'lib/core/exercise_catalog.g.dart').write_text(dart)
    # Web: inline between markers.
    p = ROOT / 'web/index.html'
    html = p.read_text()
    a, b = '<script id="exart" type="application/json">', '</script><!--/exart-->'
    block = a + blob + b
    if a in html:
        i = html.index(a); j = html.index(b, i) + len(b)
        html = html[:i] + block + html[j:]
    else:
        html = html.replace('</body>', block + '\n</body>', 1)
    p.write_text(html)
    print(f'{len(CAT)} exercises, {len(art_used)} drawings, {len(blob)//1024} KB')


if __name__ == '__main__':
    if len(sys.argv) > 2 and sys.argv[1] == 'preview':
        preview(sys.argv[2])
    else:
        write_outputs()
