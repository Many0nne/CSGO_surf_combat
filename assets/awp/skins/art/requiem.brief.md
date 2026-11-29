# Prompt (to paste into the image model, with `gabarit_masque.png` attached as the input image)

Result: `requiem.png` (first draft accepted, overlap 0.963, 0.989 after `deform`). Note for a next brief: the fine
details (lace, small notes, small leaves) end up 1 to 2 texels wide in game and alias; ask for bolder, simpler shapes
(no line thinner than ~0.5 % of the image height) and a bigger main subject.

```text
Design a decorative CUT-PAPER panel that exactly fills the black shape of the attached template image. The black shape is an irregular flat panel: a long narrow horizontal band on the left that widens into a larger section on the right, with two white openings (a small rectangular one in the middle, a rounded octagonal one further right). Keep the exact same canvas size, shape position and outline. Everything outside the black shape and inside the two openings stays plain white. Flat 2D artwork, seen straight on: no perspective, no 3D object, no shading of the panel, no reflections, even flat lighting. No text, no letters, no logo, no signature.

STYLE: a real 18th-century Viennese "Scherenschnitt" (scissor-cut paper silhouette), as made in Vienna in the 1780s: figures and ornaments cut from thin matte black paper with fine scissors and glued flat on aged ivory laid paper. Photographed flat, as a straight-on scan of the real object.
- Every shape is a solid flat black silhouette with a crisp, delicate cut edge. Details come ONLY from cut-outs inside the black (lace cuffs, the eye hole of the mask, ribbon edges), never from shading. Shapes are bold and readable at a small size; fine lace work only in a few places.
- Second technique, used sparingly: music handwritten with a quill in brown iron-gall ink on the ivory paper (five-line staves, quick confident notes, a few slurs). Flat brown ink, slightly uneven.
- A few thin lines of flat matte gold leaf: the staff lines on the unrolling sheet and the thin frame of the oval medallion. Nothing else is gold.
- Colour comes only from the materials: no glow, no neon, no gradients, no airbrush, no sparkles, no fantasy colours.
- Restraint: at least half of the surface is plain ivory paper with nothing on it. One main subject, a few secondary elements, lots of calm empty space.

PALETTE (only these materials): aged ivory laid paper (warm cream, faint chain lines, no stains); matte black cut paper for all silhouettes; brown iron-gall ink for the notes; gold leaf for thin lines only; one small accent of deep oxblood red: a wax seal.

COMPOSITION:
1. MAIN SUBJECT, at the right end of the long narrow band, just before it meets the wider section, directly above the small rectangular opening: the half-length silhouette (head, shoulders, one arm) of a mysterious masked visitor in 18th-century dress, in profile facing LEFT: large tricorn hat, long dark cloak with a high collar, a carnival mask with a strange, slightly grotesque profile (eye hole cut out so the ivory shows through). The arm stretches out to the left, lace cuff at the wrist, the hand holding out a folded sheet of music sealed with the small red wax seal. The WHOLE figure fits inside the narrow band, between its top and bottom edges: not cut by the edges, not crossing the openings.
2. The long narrow band on the left: from the held sheet, a long ribbon of music paper unrolls and floats horizontally towards the left end, gently waving, with gold staff lines and brown handwritten notes. It thins out and ends with two or three loose sheets and a single quill pen near the left end. Sparse, elegant, lots of ivory between the elements.
3. The wide section on the right: in the upper area to the right of the octagonal opening, a small oval medallion framed by a thin gold line, containing the black cut-paper profile bust of a young 18th-century gentleman with a powdered wig tied in a queue with a ribbon bow, facing LEFT. Fully inside the shape, not touching the opening. Around the octagonal opening: two or three small loose sheets of handwritten music drifting down, nothing else.
4. Keep a thin band along the whole outline of the shape (about 1% of the image height) free of important detail: a plain border is added there afterwards.

AVOID: neon, glow, rainbow colours, glossy fantasy art, digital painting look, busy over-detailed surface, symmetry or repeating patterns, clip-art music notes or treble clefs used as decoration, musical instruments, anything cut by the openings or the edges, text or letters, photorealistic 3D, blur, noise, a recognizable actor's face.

OUTPUT: PNG, same aspect ratio and size as the input (2520 x 1080), as sharp as possible. Several variants welcome.
```
