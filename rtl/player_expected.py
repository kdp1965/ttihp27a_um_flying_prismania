"""What the model says a program shows: the pins' six bits for every pixel of a frame counted from
reset (or from a restart, which is the same thing to the chip).

    expected(program, frame)   ->  480 x 640, each {red[1:0], green[1:0], blue[1:0]}

Program 7 is four galaxies, and 'version' says which (the pins {ui_in[6], ui_in[1]} at reset).

The shows' scripts and memories are worked out once each, the first time a program needs them.
"""
import functools
import pathlib
import sys
import numpy as np

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "model"))
import prismania
import flash_image


@functools.lru_cache(maxsize=None)
def show(program):
    """A program's script and the sequencer's setup for every frame, and its memory if it has one."""
    if program == 2:
        return flash_image.fireworks() + (None,)
    if program == 3:
        return flash_image.tunnel_show() + (flash_image.tunnel_memory(),)
    if program == 4:
        return flash_image.tunnel_show(bolts=False) + (flash_image.fine_tunnel_memory(),)     # the same flight, with no bolts
    if program == 5:
        return flash_image.pig_show() + (flash_image.pig_memory(),)
    if program == 6:
        return flash_image.second_flock_show() + (flash_image.second_flock_memory(),)
    if program == 7:
        return galaxy_show(0)
    raise ValueError(f"program {program} has no script")


@functools.lru_cache(maxsize=None)
def galaxy_show(version):
    """One of program 7's galaxies: its script, the setups, and its memory."""
    return flash_image.galaxy_show(version) + (flash_image.galaxy_memory(version),)


def galaxy_levels(frame, version):
    """What a galaxy shows at a frame, as the picture's levels: the tunnel's lookup, slid as the
    script says, on the wall format the script names, with the sky showing through."""
    blocks, setups, memory = galaxy_show(version)
    s, before = setups[frame], blocks[frame - 1]            # the row of the frame before holds through this one
    back, open_to_sky = prismania.tunnel_backdrop(frame, s, setups[frame - 1], memory, turn=before[4], bolt=before[5],
                                                  fine=bool(before[5] & 0x800), galaxy=True, tilt=bool(before[6]))
    return prismania.render(frame, setup=s, backdrop=back, planes_off=True, light_off=bool(before[1] & 4),
                            backdrop_open=open_to_sky, tilt=bool(before[6]))


@functools.lru_cache(maxsize=None)
def pictures(program):
    """A sprite program's pictures to go behind its birds, as texels (program 5 has none)."""
    return flash_image.second_flock_pictures() if program == 6 else []


@functools.lru_cache(maxsize=None)
def picture():
    """Program 1's picture as colors."""
    return flash_image.image()[1]


def expected(program, frame, version=0):
    """'version': for program 7, which of its four galaxies."""
    if program == 7:
        levels = galaxy_levels(frame, version)
        return (levels[..., 0] << 4) | (levels[..., 1] << 2) | levels[..., 2]
    if program == 0:
        levels = prismania.render(frame)
    elif program == 1:
        levels = prismania.render(frame, backdrop=picture())
    else:
        blocks, setups, memory = show(program)
        s, before = setups[frame], blocks[frame - 1]           # the row of the frame before holds through this one
        if program == 2:
            scene, colors = flash_image.scene_at(frame - 1)
            levels = prismania.render(frame, setup=s, backdrop=flash_image.scene_colors(scene, colors),
                                  planes_off=True, light_off=bool(before[1] & 4))
        elif program in (3, 4):
            back = prismania.tunnel_backdrop(frame, s, setups[frame - 1], memory, turn=before[4], bolt=before[5], fine=program == 4)
            levels = prismania.render(frame, setup=s, backdrop=back, planes_off=True)
        else:
            # A sprite program's script can put one of the program's pictures behind the birds.
            behind = flash_image.sprite_backdrop(before[4], pictures(program))
            levels = prismania.render(frame, setup=s, sprites=memory, light_off=True, backdrop_texels=behind)
    return (levels[..., 0] << 4) | (levels[..., 1] << 2) | levels[..., 2]


def compare(got, program, frame, label="", version=0):
    """Print how one frame from the chip compares; returns the number of pixels that differ."""
    want = expected(program, frame, version)
    wrong = int((got != want).sum())
    print(f"   {label}program {program}, frame {frame}: {wrong} mismatching pixels")
    if wrong:
        y, x = np.argwhere(got != want)[0]
        print(f"      first at x={x} y={y}: chip {got[y, x]:06b}, model {want[y, x]:06b}")
    return wrong
