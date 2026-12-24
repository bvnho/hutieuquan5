"""Vẽ logo tô hủ tiếu của quán (màu theo docs/QUY-DINH-UI.md) và tạo mọi bản cần dùng:
logo công ty, logo ngang cho web, ảnh đăng nhập, biểu tượng module, biểu tượng app Android + iOS.

Đổi hình hoặc màu ở đây rồi chạy lại từ thư mục mobile:  python tool/tao_bieu_tuong.py
"""
import json
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ANH = Path("../addons/hutieu_shop/static")
WEB = ANH / "img/hutieu_quan5.png"
NAVY, XANH, TRANG = (11, 35, 69, 255), (18, 83, 204, 255), (255, 255, 255, 255)
K = 16  # vẽ lớn 16 lần rồi thu nhỏ cho mịn


def to_net():
    """Tô hủ tiếu ba làn khói, nền trong suốt. Tọa độ theo khung 360x250 của logo cũ."""
    im = Image.new("RGBA", (360 * K, 250 * K), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    o = lambda *v: [x * K for x in v]

    def net(diem, rong, mau):  # nét tròn đầu
        r = rong * K / 2
        for x, y in diem:
            d.ellipse((x * K - r, y * K - r, x * K + r, y * K + r), fill=mau)

    for tam in (136, 180, 224):  # khói
        net([(tam + 9 * math.sin((y - 22) / 78 * 3 * math.pi + .6), y) for y in (22 + i * .1 for i in range(781))], 8, XANH)
    # thân tô: nửa elip dưới, viền navy, lòng xanh
    for le, mau in ((0, NAVY), (6, XANH)):
        d.pieslice(o(62 + le, 52 + le, 298 - le, 238 - le), 0, 180, fill=mau)
    for y in (166, 184, 202):  # sợi
        w = 76 - (y - 166) * .45
        net([(180 + w * t / 200, y + 9 * (1 - (t / 200) ** 2)) for t in range(-200, 201)], 6, TRANG)
    d.rounded_rectangle(o(140, 230, 220, 246), 6 * K, fill=NAVY)  # chân
    d.rounded_rectangle(o(50, 130, 310, 148), 9 * K, fill=NAVY)  # miệng
    return im.crop(im.getbbox())


def vua(to, rong, cao):
    k = min(rong / to.width, cao / to.height)
    return to.resize((max(1, round(to.width * k)), max(1, round(to.height * k))), Image.LANCZOS)


def o_vuong(to, canh, ti_le, nen):
    im = Image.new("RGBA", (canh, canh), nen)
    h = vua(to, canh * ti_le, canh * ti_le)
    im.alpha_composite(h, ((canh - h.width) // 2, (canh - h.height) // 2))
    return im


def main():
    to = to_net()
    vua(to, 900, 720).save("logo.png", optimize=True)
    vua(to, 720, 500).save(ANH / "img/logo.png", optimize=True)
    # biểu tượng app "Quán hủ tiếu" trong Odoo: nền xanh nhạt bo góc
    nen = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    ImageDraw.Draw(nen).rounded_rectangle((0, 0, 1023, 1023), 180, fill=(234, 242, 255, 255))
    nen.alpha_composite(o_vuong(to, 1024, .74, (0, 0, 0, 0)))
    nen.resize((256, 256), Image.LANCZOS).save(ANH / "description/icon.png", optimize=True)

    # logo ngang 256x80 (vẽ ở 3x): tô hủ tiếu + tên quán, dùng cho thanh trên và website
    ngang = Image.new("RGBA", (768, 240), (0, 0, 0, 0))
    h = vua(to, 270, 216)
    ngang.alpha_composite(h, (0, (240 - h.height) // 2))
    d, chu = ImageDraw.Draw(ngang), ImageFont.truetype("assets/fonts/Roboto-Bold.ttf", 102)
    d.text((300, 110), "Hủ tiếu", font=chu, fill="#0b2345", anchor="ls")
    d.text((300, 214), "Quận 5", font=chu, fill="#1253cc", anchor="ls")
    ngang.save(WEB, optimize=True)

    res = Path("android/app/src/main/res")
    for ten, dp in (("mdpi", 1), ("hdpi", 1.5), ("xhdpi", 2), ("xxhdpi", 3), ("xxxhdpi", 4)):
        o_vuong(to, round(48 * dp), .8, TRANG).save(res / f"mipmap-{ten}" / "ic_launcher.png", optimize=True)
        # Android 8 trở lên: lớp trước 108dp, vùng luôn hiện là 66dp ở giữa
        o_vuong(to, round(108 * dp), .5, (0, 0, 0, 0)).save(res / f"mipmap-{ten}" / "ic_launcher_foreground.png", optimize=True)
    bo = Path("ios/Runner/Assets.xcassets/AppIcon.appiconset")
    for i in json.loads((bo / "Contents.json").read_text())["images"]:
        canh = round(float(i["size"].split("x")[0]) * int(i["scale"][0]))
        o_vuong(to, canh, .74, TRANG).convert("RGB").save(bo / i["filename"], optimize=True)  # iOS không nhận nền trong suốt


if __name__ == "__main__":
    main()
