# Written by the text adventure from The Lunar Cartographer, its opening scene.
# Re-export rather than edit: `bin/rails renpy:export` overwrites this file.

init 1 python:
    config.name = "The Lunar Cartographer"

define narrator = Character(None, image="c1")
image side c1 = Transform(Placeholder("girl", text="Isbet Marrow"), crop=(0.0, 0.0, 1.0, 0.6), crop_relative=True, ysize=270, fit="contain")
image bg l1 = Placeholder("bg")
image c2 neutral = Placeholder("boy", text="Grenn Ollivar")

label start:
    scene bg l1
    show c2 neutral at right
    "Your pen stops halfway through a bearing, because there is somebody breathing in the doorway."
    "Old Grenn has come up to the third floor after dark, which in four years he has never once done, and he is holding his ledger flat against his chest like a man who means to read aloud from it."
    "The lamp throws his shadow across the half-finished map, across the two blocks of the Larkspur Quarter you have not been able to make agree since morning."
    "He does not say anything."
    "Neither do you."
    "Plaster ticks down out of the ceiling between you, and below the window Mournwell Lane has already gone silver, and somewhere under the floorboards the building begins, very slightly, to turn."
    return
