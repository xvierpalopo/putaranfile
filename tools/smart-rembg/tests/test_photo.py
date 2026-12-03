"""Photo end-to-end + white-halo gate (needs models)."""
import numpy as np
from PIL import Image

import halo
from conftest import OUT, PHOTO


def test_photo_rgba_and_no_halo():
    res = halo.report(str(PHOTO), str(OUT), name="photo_test")
    rgba = np.asarray(Image.open(res["files"]["rgba"]))
    assert rgba.shape[2] == 4  # RGBA
    a = rgba[..., 3]
    assert (a == 255).mean() > 0.01 and (a == 0).mean() > 0.3  # real object + real transparency
    ours, naive = res["ours"], res["naive_same_alpha"]
    assert ours["ring_px"] > 500
    assert ours["mean_excess_luma"] < 0.6 * naive["mean_excess_luma"]  # decontamination must clearly beat naive
    assert ours["white_fringe_pct"] < 0.5 and ours["white_fringe_pct"] <= naive["white_fringe_pct"]
