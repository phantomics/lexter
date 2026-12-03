(defpackage #:lexter/pcf
  (:use #:cl)
  (:export ;; Loaders
           #:load-pcf
           #:load-bdf
           #:load-raw-font
           #:load-font
           #:parse-raw-font
           #:raw-font-path-p
           #:load-pbm-font
           #:load-cp437-font
           ;; Font struct (shared by PCF, BDF, PBM)
           #:bitmap-font
           #:bitmap-font-cell-width
           #:bitmap-font-cell-height
           #:bitmap-font-ascent
           #:bitmap-font-glyph-count
           #:bitmap-font-bitmaps
            #:bitmap-font-encoding
            #:bitmap-font-wide-glyphs
            #:glyph-index)
  (:shadowing-import-from #:chipz #:gzip #:make-decompressing-stream))

(defpackage #:lexter/width
  (:use #:cl)
  (:export #:char-width
           #:unicode-width-class
           #:width-policy
           #:make-width-policy
           #:width-policy-ambiguous-width
           #:width-policy-overrides
           #:*default-width-policy*
           #:+unicode-version+))

(defpackage #:lexter/atlas
  (:use #:cl #:lexter/pcf)
  (:export #:build-atlas
           #:pack-atlas
           #:upload-atlas
           #:atlas-columns-for
           #:tile-set
           #:make-tile-set
           #:tile-set-p
           #:tile-set-name
           #:tile-set-width
           #:tile-set-height
           #:tile-set-scale
           #:tile-set-count
           #:tile-stand-in
           #:tile-colors
           #:tile-set-fit
           #:tile-layout
           #:tile-layout-scale
           #:tile-layout-cols
           #:tile-layout-rows
           #:tile-layout-cells
           #:atlas-tile-layout
           #:atlas-tile-glyph-p
           #:atlas-tile-start
           #:atlas-tile-end
           #:atlas-tiles
           #:atlas-tile-pixels
           #:atlas-tile-texture-cols
           #:atlas-tile-texture-id
           #:matrix-tiles
           #:tile-set-kind
           #:tile-set-tiles
           #:tile-set-palette
           #:tile-set-offset
           #:tile-set-transparency
           #:tile-set-cycle-a
           #:tile-set-cycle-b
           #:tile-set-grouping
           #:tile-set-tile-palette
           #:+max-texture-tiles+
           #:+tile-name-base+
           #:+max-tile-scale+
           #:add-cursor-glyphs
           #:atlas
           #:atlas-texture-id
           #:atlas-cell-width
           #:atlas-cell-height
           #:atlas-cols
           #:atlas-rows
           #:atlas-glyph-index
           #:atlas-glyph-wide-p
           #:glyph-pixels
           #:glyph-ink
           #:atlas-width-policy
           ;; Generated glyphs, by name and by position (LEXTER-D89)
           #:+generated-glyph-base+
           #:+first-font-position+
           #:+empty-glyph+
           #:+cursor-block-glyph+
           #:+cursor-underline-glyph+
           #:+cursor-bar-glyph+
           #:+cursor-outline-glyph+
           #:+cursor-outline-left-glyph+
           #:+cursor-outline-right-glyph+
           #:+replacement-glyph+
           #:+no-glyph-glyph+
           #:+empty-glyph-position+
           #:+replacement-glyph-position+
           #:+no-glyph-position+
           #:+underline-glyph+
           #:line-glyph-position))

(defpackage #:lexter/manifests
  (:use #:cl)
  (:import-from #:specops
                #:defmanifest #:defenum #:marshal #:unmarshal
                #:manifest-check-failed)
  (:export ;; Sizes and values
           #:+record-bytes+
           #:+plain-glyph-words+
           #:+inline-glyph-words+
           #:+text-cell-bytes+
           #:+texel-bytes+
           #:+continuation-marker+
           #:+overlay-bytes+
           ;; Record arrays
           #:record-array
           #:make-record-array
           #:record-array-count
           #:write-plain-record
           #:patch-plain-record
           #:read-plain-record
           #:read-record-common
           #:read-plain-record*
           #:read-record-common*
           #:read-glyph-word*
           #:patch-record-common
           #:record-format
           ;; The inline-color format (LEXTER-D82)
           #:write-inline-record
           #:patch-inline-record
           #:read-inline-record
           #:read-inline-record*
           #:inline-colors-of
           ;; The tile format (LEXTER-D91)
           #:write-tile-record
           #:patch-tile-record
           #:read-tile-record
           #:read-tile-record*
           #:records-cycle-p
           #:glyph-format-p
           #:format-glyph-words
           #:copy-records
           #:clear-records
           ;; Glyph words by number
           #:record-glyph
           #:record-ink-slot
           #:record-selector
           #:record-mask
           #:record-type-bits
           #:record-layer-p
           #:record-topmost-layer
           ;; Invariants
           #:record-invariant-violations
           #:half-pair-violations
           #:*check-records*
           #:check-record
           ;; Text cells
           #:text-array
           #:make-text-array
           #:text-array-count
           #:write-text-cell
           #:patch-text-cell
           #:read-text-cell
           #:text-cell-continuation-p
           #:copy-text-cells
           #:clear-text-cells
           ;; Terminal rows
           #:make-terminal-row-array
           #:write-terminal-row
           #:patch-terminal-row
           #:read-terminal-row
           ;; Texels
           #:write-swatch-texel
           #:read-swatch-texel
           #:write-palette-texel
           #:read-palette-texel
           ;; Overlay instances (LEXTER-D93)
           #:overlay-array
           #:make-overlay-array
           #:overlay-array-count
           #:write-overlay-placement
           #:read-overlay-placement
           #:copy-record-to-overlay
           #:overlay-record
           #:overlay-invariant-violations))

(defpackage #:lexter/grid
  (:use #:cl)
  (:import-from #:lexter/manifests
                #:record-array #:make-record-array #:+plain-glyph-words+
                #:write-plain-record #:patch-plain-record #:read-plain-record
                #:read-record-common #:patch-record-common #:record-format
                #:copy-records #:clear-records
                #:record-glyph #:record-ink-slot #:record-selector #:record-mask
                #:record-type-bits #:record-layer-p #:record-topmost-layer
                #:write-inline-record #:glyph-format-p #:format-glyph-words
                #:text-array #:make-text-array)
  (:export ;; Grid creation and access
           #:make-display-grid
           #:display-grid
           #:display-grid-cols
           #:display-grid-rows
           #:display-grid-records
           #:display-grid-atlas
           #:display-grid-palette-slot
           #:cell-index
           #:resize-grid
           ;; Surfaces
           #:surface
           #:surface-p
           #:make-surface
           #:resize-surface
           #:surface-text
           ;; Records
           #:write-text-record
           #:clear-cell
           #:cell-glyph
           #:cell-swatch
           #:continuation-p
           #:wide-left-p
           ;; Change stamps (LEXTER-D113)
           #:next-change-stamp
           #:row-stamp
           #:touch-row
           #:touch-all-rows
           ;; Uploads and clocks (LEXTER-D113)
           #:record-upload-state
           #:make-record-upload-state
           #:plan-record-uploads
           #:display-grid-clock-masks
           #:display-grid-stamps
           #:+clock-blink+))

(defpackage #:lexter/surface
  (:use #:cl)
  (:import-from #:lexter/manifests
                #:+continuation-marker+ #:*check-records* #:check-record
                #:write-plain-record #:patch-plain-record #:read-record-common
                #:patch-record-common #:copy-records
                #:record-glyph #:record-ink-slot #:record-selector
                #:write-inline-record #:patch-inline-record #:inline-colors-of
                #:record-format #:+inline-glyph-words+
                #:write-tile-record #:patch-tile-record
                #:write-text-cell #:read-text-cell)
  (:import-from #:lexter/grid
                #:display-grid-cols #:display-grid-rows #:display-grid-records
                #:display-grid-atlas #:display-grid-palette-slot
                #:surface-p #:surface-text #:cell-index #:touch-row
                #:continuation-p #:wide-left-p)
  (:export #:char-glyph
           #:put-char
           #:put-string
           #:put-glyph
           #:put-cell
           #:put-tile
           #:put-tiles
           #:put-tile-string
           #:tile-font-tile
           #:tile-palette
           #:make-tile-palette
           #:bind-tile-sets
           #:tile-palette-slot
           #:tile-palette-bytes
           #:tile-palette-generation
           #:tile-palette-index
           #:tile-palette-swatches
           #:+tile-palette-base+
           #:fill-cells
           #:clear-cells
           #:surface-char
           #:surface-string
           #:compose-surface))

(defpackage #:lexter/overlays
  (:use #:cl)
  (:import-from #:lexter/manifests
                #:+overlay-bytes+ #:overlay-array #:make-overlay-array
                #:overlay-array-count #:write-overlay-placement #:read-overlay-placement
                #:copy-record-to-overlay #:make-record-array #:copy-records
                #:write-plain-record #:read-record-common #:patch-record-common
                #:record-format #:record-topmost-layer #:record-ink-slot
                #:record-glyph #:write-inline-record #:inline-colors-of #:read-tile-record*)
  (:import-from #:lexter/grid
                #:display-grid-cols #:display-grid-records #:display-grid-atlas
                #:cell-index #:continuation-p #:wide-left-p)
  (:import-from #:lexter/atlas
                #:+generated-glyph-base+ #:+cursor-block-glyph+ #:+cursor-underline-glyph+
                #:+cursor-bar-glyph+ #:+cursor-outline-glyph+ #:atlas-tile-glyph-p
                #:+cursor-outline-left-glyph+ #:+cursor-outline-right-glyph+)
  (:export #:overlay-list
           #:make-overlay-list
           #:overlay-list-instances
           #:overlay-list-count
           #:clear-overlay-list
           #:add-record-overlay
           #:cursor-cells
           #:exchange-for-cursor
           #:add-block-cursor
           #:cursor-glyph
           #:add-glyph-cursor
           #:cursor-color
           #:add-cursor
           #:tile-cell-p
           #:cursor-phase-on-p
           #:cursor-phase-change-in
           ;; Highlights (LEXTER-O88)
           #:highlight-columns
           #:add-highlight
           ;; Damage (LEXTER-D145)
           #:overlay-damage-state
           #:make-overlay-damage-state
           #:overlay-damage-state-instances
           #:plan-overlay-damage))

(defpackage #:lexter/cpu-renderer
  (:use #:cl)
  (:export #:cycle-position
           #:pixel-color
           #:image
           #:make-image
           #:make-palette-store
           #:palette-store-slots
           #:set-palette-store-slot
           #:cell
           #:make-cell
           #:decode-cell
           #:pixel-slot
           #:render-grid
           ;; Entries (LEXTER-D190)
           #:entry
           #:make-entry
           #:entry-grid
           #:entry-atlas
           #:entry-overlays
           #:entry-x
           #:entry-y
           #:entry-scale
           #:entry-rows
           #:entry-right
           #:entry-bottom
           #:render-entries))

(defpackage #:lexter/swatches
  (:use #:cl)
  (:import-from #:lexter/manifests
                #:write-swatch-texel #:read-swatch-texel
                #:write-palette-texel #:read-palette-texel)
  (:export ;; Constants
           #:+range-size+
           #:+store-size+
           #:+store-ranges+
           #:+first-edition-ranges+
           #:+max-table-ranges+
           #:+palette-entries+
           #:+palette-bytes+
           ;; Palettes
           #:palette
           #:make-default-palette
           ;; Stores
           #:swatch-store
           #:make-swatch-store
           #:swatch-store-display-table
           #:swatch-store-usable-ranges
           #:range-owner
           #:store-swatch
           ;; Tables
           #:swatch-table
           #:make-swatch-table
           #:swatch-table-id
           #:swatch-table-store
           #:swatch-table-count
           #:swatch-table-ranges
           #:swatch-table-version
           #:swatch-table-released
           #:swatch-table-default
           #:swatch-table-full-p
           #:intern-swatch
           #:append-swatch
           #:table-swatch
           #:bump-swatch-table-version
           #:release-swatch-table
           ;; Uploads
           #:swatch-upload-records
           #:make-swatch-upload-records
           #:plan-swatch-uploads
           ;; Palette slots (LEXTER-D92)
           #:+default-palette-slots+
           #:palette-slots
           #:make-palette-slots
           #:palette-slot-count
           #:allocate-palette-slot
           #:palette-slots-exhausted
           #:release-palette-slot
           #:palette-slot-owner
           #:record-palette-slot))

(defpackage #:lexter/shaders
  (:use #:cl)
  (:export #:+cell-vert+
           #:+cell-frag+))

(defpackage #:lexter/frame-stats
  (:use #:cl)
  (:import-from #:lexter/manifests #:+overlay-bytes+)
  (:import-from #:lexter/grid
                #:display-grid-rows #:display-grid-stamps #:display-grid-clock-masks
                #:+clock-blink+)
  (:import-from #:lexter/overlays
                #:overlay-list-count #:overlay-list-instances
                #:overlay-damage-state #:make-overlay-damage-state
                #:overlay-damage-state-instances #:plan-overlay-damage)
  (:export #:now-ns
           #:*stages*
           #:frame-stats
           #:make-frame-stats
           #:reset-frame-stats
           #:frame-stats-capacity
           #:frame-stats-origin
           #:frame-stats-ticks
           #:frame-stats-frames
           #:frame-stats-byte-totals
           ;; Recording a tick
           #:begin-tick
           #:mark-stage
           #:skip-stage
           #:note-output-bytes
           #:end-tick
           #:current-tick
           #:record-gpu-times
           #:predict-damage
           ;; Reading
           #:held-ticks
           #:tick-value
           #:samples
           #:stage-total
           #:summarize))

(defpackage #:lexter/renderer
  (:use #:cl #:lexter/atlas #:lexter/grid #:lexter/shaders)
  (:import-from #:lexter/swatches
                #:+store-size+ #:+palette-entries+ #:make-default-palette
                #:swatch-upload-records #:make-swatch-upload-records
                #:plan-swatch-uploads #:+default-palette-slots+ #:record-palette-slot)
  (:export #:make-renderer
           #:render-state
           #:render-state-atlas
           #:render-state-win-w
           #:render-state-win-h
           #:render-state-pixel-scale
           #:set-palette
           #:upload-palette
           #:upload-swatches
           #:render-state-palette-slots
           #:+default-palette-slots+
           #:render-frame
           #:update-viewport
           #:set-pixel-scale
           #:pixel-scale
           #:scaled-cell-size
           #:destroy-renderer
           ;; Offscreen render target (post-processing + screenshots)
           #:enable-offscreen
           #:disable-offscreen
           #:offscreen-enabled-p
           #:resize-offscreen
           #:present-offscreen
           #:capture-pixels
           ;; GPU timer queries, for frame statistics (LEXTER-0034)
           #:enable-gpu-timers
           #:disable-gpu-timers
           #:gpu-timers-enabled-p))

;;; ---------------------------------------------------------------------------
;;; Terminal Model (Phase 2)
;;; ---------------------------------------------------------------------------

(defpackage #:lexter/model
  (:use #:cl)
  (:import-from #:lexter/manifests
                #:write-palette-texel #:read-palette-texel
                #:+continuation-marker+
                #:text-array #:make-text-array #:text-array-count
                #:write-text-cell #:patch-text-cell #:read-text-cell
                #:text-cell-continuation-p #:copy-text-cells #:clear-text-cells
                #:make-terminal-row-array
                #:write-terminal-row #:patch-terminal-row #:read-terminal-row)
  (:import-from #:lexter/swatches
                #:palette #:make-default-palette
                #:make-swatch-store #:make-swatch-table #:swatch-table
                #:swatch-table-default #:intern-swatch)
  (:export ;; Screen creation
           #:make-screen
           #:screen
           #:screen-cols
           #:screen-rows
           #:screen-mode
           ;; Colors
           #:color
           #:+default-color+
           #:palette-color
           #:rgb-color
           #:color-palette-index
           #:color-rgb
           #:rgb-to-256
           ;; Styles
           #:style
           #:make-style
           #:copy-style
           #:style-foreground
           #:style-background
           #:style-underline-color
           #:style-bold
           #:style-underline
           #:style-line-style
           #:style-strikethrough
           #:style-overline
           #:style-reverse
           #:style-blink
           #:style-invisible
           #:+max-styles+
           #:style-table
           #:make-style-table
           #:style-table-count
           #:style-table-refused
           #:style-table-limit
           #:style-table-sweeps
           #:style-table-freed
           #:style-table-sweep-ms
           #:sweep-styles
           #:keep-style-id
           #:intern-style
           #:table-style
           #:erased-style
           #:style-table-bold-as-bright
           #:style-swatch
           #:screen-styles
           ;; Swatch interning
           #:screen-swatches
           #:intern-swatch
           #:default-swatch
           ;; Cursor
           #:cursor-col
           #:cursor-row
           #:cursor-visible-p
           #:cursor-style
           #:cursor-blink-p
           #:set-cursor-position
           #:wrap-pending-p
           #:set-wrap-pending
           #:set-cursor-style
           #:set-cursor-blink
           #:add-screen-cursor
           #:set-cursor-visible
           ;; Cell access
           #:cell-content
           #:cell-style
           #:cell-wide-p
           #:cell-continuation-p
           #:cell-codepoints
           #:set-cell-style
           ;; Terminal rows
           #:row-soft-wrap-p
           #:set-row-soft-wrap
           #:row-prompt-kind
           #:row-line-size
           ;; Write operations
           #:write-char-at
           #:write-string-at
           #:join-character
           #:erase-in-display
           #:erase-in-line
           #:erase-chars
           ;; Cursor-relative write
           #:put-char
           #:delete-char
           #:insert-chars
           #:delete-chars
           ;; Line operations
           #:insert-lines
           #:delete-lines
           ;; Scrolling
           #:line-feed
           #:reverse-line-feed
           #:scroll-up
           #:scroll-down
           #:set-scrolling-region
           ;; State
           #:resize-screen
           ;; Scrollback
           #:scrollback-lines
           #:scrollback-line
           #:history-row
           #:history-row-text
           #:history-row-codepoints
           #:history-row-soft-wrap-p
           #:scrollback-viewport-offset
           #:set-scrollback-viewport
           ;; Display flush
           #:flush-to-display
           ;; Dirty tracking
           #:any-row-dirty-p
           #:mark-screen-dirty
           ;; Palette
           #:screen-palette
           #:screen-palette-generation
           #:make-default-palette
           #:set-palette-entry
           #:set-palette-entry-rgb8
           #:get-palette-entry
           #:reset-palette))

;;; ---------------------------------------------------------------------------
;;; GUI iteration protocol (steppable window lifecycle)
;;; ---------------------------------------------------------------------------

(defpackage #:lexter/gui
  (:use #:cl)
  (:export #:gui-initialize
           #:gui-tick
           #:gui-destroy
           #:gui-window
           #:gui-alive-p
           #:run-gui-loop
           #:desktop-compositing-p
           #:monitor-refresh-rate
           #:mode-refresh-rate
           ;; Waiting (LEXTER-DRAFT-frame-pacing-D3, LEXTER-DRAFT-frame-pacing-O2)
           #:gui-next-deadline
           #:wait-seconds
           #:wait-for-work
           #:post-empty-event
           #:watch-descriptor
           #:unwatch-descriptor
           #:descriptor-armed-p
           #:start-descriptor-watcher
           #:stop-descriptor-watcher
           #:with-descriptor-watcher))

(defpackage #:lexter/demo
  (:use #:cl #:lexter/pcf #:lexter/atlas #:lexter/grid #:lexter/renderer #:lexter/surface)
  (:import-from #:lexter/swatches
                #:make-swatch-store #:swatch-store-display-table #:intern-swatch)
  (:export #:run-demo
           #:run-cjk-demo
           ;; 24-bit color drawn inline (LEXTER-D82)
           #:run-color-demo
           #:detect-hidpi-scale
           #:draw-color-demo
           #:wave-color
           #:complement-color
           #:*color-demo-size*
           ;; Fonts drawn on the CPU (LEXTER-D192)
           #:*sample-lines*
           #:*enlarge-below*
           #:font-row
           #:font-row-name
           #:font-row-atlas
           #:font-row-scale
           #:font-row-label
           #:font-row-sample
           #:font-list
           #:make-font-list
           #:font-list-main-atlas
           #:font-list-rows
           #:font-list-title
           #:font-list-footer
           #:font-list-width
           #:font-list-height
           #:font-list-list-top
           #:font-list-list-bottom
           #:font-list-max-scroll
           #:font-list-scrolled
           #:font-list-entries
           #:render-font-list
           #:presenter
           #:make-presenter
           #:presenter-upload
           #:present
           #:destroy-presenter
           #:get-demo-fonts
           #:run-font-demo))
