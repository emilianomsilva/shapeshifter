proc overlayInitialOpenFor(w: Widget; id: string; retained: RetainedStateStore): bool =
  if id in retained and retained[id].hasOverlayInit: retained[id].overlayOpenR
  elif w.hasOverlayOpen: w.overlayOpen
  else: w.kind != wkTooltip

proc overlaySpecFor(w: Widget): OverlaySpec =
  if w.kind == wkDialog:
    result = OverlaySpec(kind: okModal, triggerId: w.triggerId,
                         closeOnClickOutside: true, closeOnEsc: true,
                         trapFocus: true, backdropColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 110'u8),
                         openTransform: Transform2D(translateX: 0.0'f32, translateY: 0.0'f32,
                                                    scaleX: 1.0'f32, scaleY: 1.0'f32,
                                                    rotationRad: 0.0'f32, originX: 0.0'f32, originY: 0.0'f32),
                         closedTransform: Transform2D(translateX: 0.0'f32, translateY: 12.0'f32,
                                                      scaleX: 0.96'f32, scaleY: 0.96'f32,
                                                      rotationRad: 0.0'f32, originX: 0.0'f32, originY: 0.0'f32))
  elif w.kind == wkBottomSheet:
    result = OverlaySpec(kind: okDrawer, triggerId: w.triggerId,
                         closeOnClickOutside: true, closeOnEsc: true,
                         trapFocus: false, backdropColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 110'u8),
                         openTransform: Transform2D(translateX: 0.0'f32, translateY: 0.0'f32,
                                                    scaleX: 1.0'f32, scaleY: 1.0'f32,
                                                    rotationRad: 0.0'f32, originX: 0.0'f32, originY: 0.0'f32),
                         closedTransform: Transform2D(translateX: 0.0'f32, translateY: 240.0'f32,
                                                      scaleX: 1.0'f32, scaleY: 1.0'f32,
                                                      rotationRad: 0.0'f32, originX: 0.0'f32, originY: 0.0'f32))
  elif w.kind == wkPopupMenu:
    result = OverlaySpec(kind: okPopover, triggerId: w.triggerId,
                         closeOnClickOutside: true, closeOnEsc: true,
                         trapFocus: false, backdropColor: Color(r: 0'u8, g: 0'u8, b: 0'u8, a: 0'u8),
                         openTransform: Transform2D(translateX: 0.0'f32, translateY: 0.0'f32,
                                                    scaleX: 1.0'f32, scaleY: 1.0'f32,
                                                    rotationRad: 0.0'f32, originX: 0.0'f32, originY: 0.0'f32),
                         closedTransform: Transform2D(translateX: 0.0'f32, translateY: -4.0'f32,
                                                      scaleX: 0.96'f32, scaleY: 0.96'f32,
                                                      rotationRad: 0.0'f32, originX: 0.0'f32, originY: 0.0'f32))
