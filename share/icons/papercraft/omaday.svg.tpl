<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512">
  <title>Omaday</title>
  <desc>A bound Moleskine-style journal seen from the front: a dark cover with a subtle spine, pale pages peeking out the right edge, and a vertical elastic band in the highlight, each piece with a hard shadow.</desc>
  <g transform="translate(256 256) scale(1.2) translate(-256 -256)">
    <!-- Peeking pale page block with a subtle fore-edge groove. -->
    <rect x="148" y="102" width="268" height="308" rx="18" fill="{{ icon_shadow }}" transform="translate(0 8)"/>
    <rect x="148" y="102" width="268" height="308" rx="18" fill="{{ icon_paper }}"/>
    <rect x="394" y="136" width="10" height="240" rx="5" fill="{{ icon_ink }}" opacity=".28"/>
    <!-- Matte hardcover with tighter corners on the spine and rounder corners on the fore-edge. -->
    <path d="M110 86H362Q388 86 388 112V400Q388 426 362 426H110Q96 426 96 412V100Q96 86 110 86Z" fill="{{ icon_shadow }}" transform="translate(0 8)"/>
    <path d="M110 86H362Q388 86 388 112V400Q388 426 362 426H110Q96 426 96 412V100Q96 86 110 86Z" fill="{{ icon_body }}" stroke="{{ icon_edge }}" stroke-width="5"/>
    <!-- Subtle spine strip and binding crease. -->
    <path d="M110 88H150V424H110Q98 424 98 412V100Q98 88 110 88Z" fill="{{ icon_edge }}" opacity=".45"/>
    <rect x="150" y="88" width="6" height="336" fill="{{ icon_shadow }}" opacity=".25"/>
    <!-- Vertical elastic band overhanging the top and bottom edges. -->
    <rect x="314" y="76" width="34" height="360" rx="12" fill="{{ icon_shadow }}" transform="translate(0 6)"/>
    <rect x="314" y="76" width="34" height="360" rx="12" fill="{{ icon_mark }}"/>
    <rect x="328" y="218" width="6" height="76" rx="3" fill="{{ icon_shadow }}" opacity=".32"/>
  </g>
</svg>
