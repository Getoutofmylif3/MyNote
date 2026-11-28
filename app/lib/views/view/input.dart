part of '../view.dart';

const int _kStylusSideButtonMask =
    kPrimaryStylusButton |
    kSecondaryStylusButton |
    kFallbackSecondaryStylusButton |
    0x40;

class _ViewportInputCoordinator {
  _ViewportInputCoordinator(this._settleSlide, this._context) {
    HardwareKeyboard.instance.addHandler(_handleKey);
  }

  final void Function(TransformCubit transformCubit) _settleSlide;
  final BuildContext _context;
  final Map<int, PointerDeviceKind> _activePointers = {};
  final Set<int> _rejectedTouchPointers = {};
  final Map<int, PointerDeviceKind> _pointerKinds = {};
  final PointerShortcutManager _shortcutManager = .new();
  int? _heldShortcutKeyId;
  int? _fastStylusPointer;
  bool _stylusButtonErasing = false;
  bool _hoverStylusButtonErasing = false;
  bool _scaleRejectedByStylus = false;
  // Keep pointer and gesture callbacks in delivery order during tool changes.
  Lock _inputLock = .new();
  int _inputGeneration = 0;

  static bool _isStylusKind(PointerDeviceKind kind) =>
      kind == .stylus || kind == .invertedStylus;

  bool _hasStylusSideButton(PointerEvent event) =>
      event.kind == .stylus && (event.buttons & _kStylusSideButtonMask) != 0;

  bool get _hasActiveStylusPointer =>
      _activePointers.values.any(_isStylusKind);

  // Only block touch while a stylus is actively in contact with the screen.
  // Artificial post-lift/hover lockouts (350-1500ms) caused severe delay when
  // panning or zooming immediately after finishing a stroke.
  bool get _isStylusBlockingTouch => _hasActiveStylusPointer;

  double _gestureScale = 1;
  double _gestureRotation = 0;
  int _gesturePointerCount = 0;
  bool? _handlerHandlesScaleGesture;
  Handler? _gestureHandler;
  RulerHandler? _ruler;
  int? _rulerPointer;
  ({int pointer, Offset center, Offset previous})? _rotationDrag;
  bool _cameraRotationGesture = false;
  bool _cameraGestureActive = false;

  bool _rotationShortcutPressed(HardwareKeyboard keyboard) {
    final activator = keybinder.getActivator(rotateDragShortcut.id);
    if (activator is! SingleActivator) return false;
    return keyboard.logicalKeysPressed.contains(activator.trigger) &&
        keyboard.isShiftPressed == activator.shift &&
        keyboard.isControlPressed == activator.control &&
        keyboard.isAltPressed == activator.alt &&
        keyboard.isMetaPressed == activator.meta;
  }

  bool get _isHandlerGesture => _handlerHandlesScaleGesture ?? true;

  void reset() {
    _inputGeneration++;
    _inputLock = .new();
    _shortcutManager.reset();
    _activePointers.clear();
    _rejectedTouchPointers.clear();
    _pointerKinds.clear();
    _rotationDrag = null;
    _cameraRotationGesture = false;
    if (_cameraGestureActive) {
      _cameraGestureActive = false;
      if (_context.mounted) {
        try {
          _context.read<EditorController>().rendererCubit.endCameraInteraction();
        } catch (_) {}
      }
    }
    _resetRulerInteraction();
    _handlerHandlesScaleGesture = null;
    _gestureHandler = null;
    _heldShortcutKeyId = null;
    _fastStylusPointer = null;
    _stylusButtonErasing = false;
    _hoverStylusButtonErasing = false;
    _scaleRejectedByStylus = false;
  }

  void dispose() {
    reset();
    HardwareKeyboard.instance.removeHandler(_handleKey);
    _shortcutManager.dispose();
  }

  bool _handleKey(KeyEvent event) {
    if (event is! KeyUpEvent || event.logicalKey.keyId != _heldShortcutKeyId) {
      return false;
    }
    _releaseHoldShortcut();
    return false;
  }

  void _releaseHoldShortcut() {
    _heldShortcutKeyId = null;
    final cubit = _context.read<EditorController>();
    if (cubit.inputCubit.state.pointers.isNotEmpty) {
      cubit.toolCubit.setTemporaryState(TemporaryState.removeAfterRelease);
    } else {
      cubit.toolCubit.resetTemporaryHandler(
        _context.read<DocumentBloc>(),
        true,
        cubit.rendererCubit,
      );
    }
  }

  Future<void> beginTrackpadGesture() => _withInputLock(() {
    _handlerHandlesScaleGesture = false;
  });

  EventContext createEventContext(BuildContext context, Size viewportSize) {
    final keyboard = HardwareKeyboard.instance;
    return EventContext(
      context,
      viewportSize,
      keyboard.isShiftPressed,
      keyboard.isAltPressed,
      keyboard.isControlPressed,
    );
  }

  bool _isTouchMoveGesture(EditorController controller) =>
      controller.inputCubit.moveEnabled &&
      controller.inputCubit.state.pointers.isNotEmpty &&
      controller.inputCubit.state.pointers.every(
        (pointer) => _pointerKinds[pointer] == .touch,
      );

  bool _isCurrentInput(int generation) =>
      _context.mounted && generation == _inputGeneration;

  Future<void> _withInputLock(FutureOr<void> Function() callback) {
    final generation = _inputGeneration;
    return _inputLock.synchronized(() async {
      if (!_isCurrentInput(generation)) return;
      await callback();
    });
  }

  Future<void> handleGesture(VoidCallback callback) => _withInputLock(() {
    if (_cameraRotationGesture) return;
    callback();
  });

  void _cancelPenPointers(List<int> pointers, _PointerInputContext input) {
    final toolState = input.cubit.toolCubit.state;
    final handlers = <Handler?>{
      input.getHandler(),
      toolState.handler,
      toolState.temporaryHandler,
    };
    for (final handler in handlers) {
      if (handler is PenHandler) {
        for (final p in pointers) {
          handler.cancelPointer(p, input.bloc);
        }
      }
    }
  }

  void _rejectTouchPointers(
    List<int> touchPointers,
    _PointerInputContext input,
  ) {
    if (touchPointers.isEmpty) return;
    _scaleRejectedByStylus = true;
    for (final p in touchPointers) {
      _activePointers.remove(p);
      _rejectedTouchPointers.add(p);
    }
    _cancelPenPointers(touchPointers, input);
    unawaited(
      _withInputLock(() async {
        for (final p in touchPointers) {
          input.cubit.inputCubit.removePointer(p);
          _pointerKinds.remove(p);
          _shortcutManager.pointerCancel(
            PointerCancelEvent(pointer: p, kind: PointerDeviceKind.touch),
          );
        }
        input.cubit.inputCubit.removeButtons();
        if (_fastStylusPointer == null) {
          _handlerHandlesScaleGesture = null;
          _gestureHandler = null;
          input.cubit.toolCubit.resetReleaseHandler(
            input.bloc,
            input.cubit.rendererCubit,
          );
        }
      }),
    );
  }

  bool handlePointer(
    PointerEvent event,
    _PointerInputContext input, {
    required double touchBottom,
  }) {
    final pointer = event.pointer;
    if (_rejectedTouchPointers.contains(pointer)) {
      if (event is PointerUpEvent || event is PointerCancelEvent) {
        _rejectedTouchPointers.remove(pointer);
        if (_rejectedTouchPointers.isEmpty && !_isStylusBlockingTouch) {
          _scaleRejectedByStylus = false;
        }
      }
      return false;
    }

    if (event is PointerDownEvent) {
      if (event.kind == .touch &&
          (event.position.dy >= touchBottom || _isStylusBlockingTouch)) {
        return false;
      }
      if (event.kind == .touch &&
          !_isStylusBlockingTouch &&
          _rejectedTouchPointers.isEmpty) {
        _scaleRejectedByStylus = false;
      }
      // Palm-before-stylus rejection: if finger/palm touched right before S Pen,
      // cancel active touch pointers so S Pen immediately writes cleanly.
      if (_isStylusKind(event.kind)) {
        final touchPointers = _activePointers.entries
            .where((entry) => entry.value == .touch)
            .map((entry) => entry.key)
            .toList();
        if (touchPointers.isNotEmpty) {
          _scaleRejectedByStylus = true;
          for (final p in touchPointers) {
            _activePointers.remove(p);
            _rejectedTouchPointers.add(p);
          }
          _cancelPenPointers(touchPointers, input);
          _activePointers[pointer] = event.kind;
          unawaited(
            _withInputLock(() async {
              for (final p in touchPointers) {
                input.cubit.inputCubit.removePointer(p);
                _pointerKinds.remove(p);
                _shortcutManager.pointerCancel(
                  PointerCancelEvent(pointer: p, kind: PointerDeviceKind.touch),
                );
              }
              input.cubit.inputCubit.removeButtons();
              _handlerHandlesScaleGesture = null;
              _gestureHandler = null;
              input.cubit.toolCubit.resetReleaseHandler(
                input.bloc,
                input.cubit.rendererCubit,
              );
              await _handlePointerDown(event, input);
            }),
          );
          return true;
        }
      }
      _activePointers[pointer] = event.kind;

      // Zero-latency synchronous path for touch navigation (1-finger pan &
      // 2-finger pinch-zoom) so panning/zooming immediately after lifting S Pen
      // never waits behind async _inputLock queues.
      if (event.kind == .touch &&
          !_inputLock.locked &&
          !_cameraRotationGesture &&
          _heldShortcutKeyId == null &&
          HardwareKeyboard.instance.logicalKeysPressed.isEmpty) {
        final cubit = input.cubit;
        final config =
            input.context.read<SettingsCubit>().state.inputConfiguration;
        final forceTouchPan =
            cubit.inputCubit.singleFingerTouchPanEnabled &&
            !cubit.isEditingText;
        final hasRepeatedTap = config.hasRepeatedTapShortcut(
          event.kind,
          event.buttons,
        );
        if (forceTouchPan && !hasRepeatedTap) {
          final isFirstPointer = cubit.inputCubit.state.pointers.isEmpty;
          if (isFirstPointer) {
            _settleSlide(cubit.transformCubit);
          }
          _shortcutManager.pointerDown(
            event,
            config,
            allowRepeatedTap: false,
          );
          _pointerKinds[pointer] = event.kind;
          cubit.inputCubit.addPointer(pointer);
          cubit.inputCubit.setButtons(event.buttons);
          cubit.toolCubit.changeTemporaryHandlerMove(cubit.rendererCubit);
          _handlerHandlesScaleGesture = false;
          return true;
        }
      }

      // Unified zero-latency synchronous path for normal stylus ink strokes:
      // Down -> Move -> Up -> Cancel all execute synchronously in strict FIFO
      // order so moves can never run before down or after up.
      if (event.kind == .stylus &&
          !_hasStylusSideButton(event) &&
          !_stylusButtonErasing &&
          !_hoverStylusButtonErasing &&
          !_inputLock.locked &&
          _activePointers.length == 1 &&
          _heldShortcutKeyId == null &&
          HardwareKeyboard.instance.logicalKeysPressed.isEmpty) {
        final handler = input.getHandler();
        final config =
            input.context.read<SettingsCubit>().state.inputConfiguration;
        final eventContext = input.getEventContext();
        final penMappedToActive =
            config.pen == const InputMapping(InputMapping.activeToolValue);
        final hasRepeatedTap =
            !handler.handlesRepeatedTap(event, eventContext) &&
            config.hasRepeatedTapShortcut(event.kind, event.buttons);
        if (handler is PenHandler &&
            penMappedToActive &&
            !hasRepeatedTap &&
            RulerHandler.getInteractiveRuler(
                  input.cubit.toolCubit.state,
                  handler,
                  event.localPosition,
                  eventContext.viewportSize,
                ) ==
                null) {
          final cubit = input.cubit;
          _cameraRotationGesture = false;
          _settleSlide(cubit.transformCubit);
          _handlerHandlesScaleGesture = true;
          cubit.inputCubit.detectPen(true);
          _shortcutManager.cancelPendingClickShortcut();
          _pointerKinds[pointer] = event.kind;
          cubit.inputCubit.addPointer(pointer);
          cubit.inputCubit.setButtons(event.buttons);
          _fastStylusPointer = pointer;
          handler.onPointerDown(event, eventContext);
          return true;
        }
      }
    } else if (!_activePointers.containsKey(pointer)) {
      // Ignore the rest of a sequence if its down was filtered out.
      return false;
    } else if (event is PointerMoveEvent) {
      if (_fastStylusPointer == pointer) {
        if (!_hasStylusSideButton(event) &&
            !_stylusButtonErasing &&
            !_cameraRotationGesture &&
            _ruler == null &&
            !_inputLock.locked &&
            input.cubit.transformCubit.state.friction == null) {
          final handler = input.getHandler();
          if (handler is PenHandler) {
            handler.onPointerMove(event, input.getEventContext());
            return true;
          }
        }
        _fastStylusPointer = null;
      }
      // Zero-latency synchronous path for stylus erasing (both toolbar Eraser
      // and S Pen side-button Eraser): bypasses _inputLock serialization and
      // 120Hz updateLastPosition emits so EraserHandler's own coalescing queue
      // tracks the stylus at full display refresh rate.
      if (_isStylusKind(event.kind) &&
          !_inputLock.locked &&
          !_cameraRotationGesture &&
          _ruler == null &&
          _isHandlerGesture) {
        final handler = input.getHandler();
        if (handler is EraserHandler &&
            (!_stylusButtonErasing || _hasStylusSideButton(event))) {
          unawaited(handler.onPointerMove(event, input.getEventContext()));
          return true;
        }
      }
      // Fast synchronous bypass for touch navigation pointer moves: avoids
      // queueing 180-240 async _inputLock closures/sec and EditorInputCubit
      // emits while ScaleGestureRecognizer drives pan/zoom directly.
      if (event.kind == .touch &&
          !_inputLock.locked &&
          !_cameraRotationGesture &&
          _ruler == null &&
          _handlerHandlesScaleGesture == false &&
          _isTouchMoveGesture(input.cubit)) {
        final result = _shortcutManager.pointerMove(event);
        if (result.releasedEvents.isEmpty) {
          return true;
        }
        unawaited(
          _withInputLock(() => _replayPointerEvents(result.releasedEvents, input)),
        );
        return true;
      }
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _activePointers.remove(pointer);
      if (_isStylusKind(event.kind) &&
          !_hasActiveStylusPointer &&
          _rejectedTouchPointers.isEmpty) {
        _scaleRejectedByStylus = false;
      }
      if (_fastStylusPointer == pointer) {
        _fastStylusPointer = null;
        if (!_inputLock.locked) {
          final cubit = input.cubit;
          if (event is PointerUpEvent) {
            cubit.inputCubit.updateLastPosition(event.localPosition);
            final handler = input.getHandler();
            if (_isHandlerGesture && handler is PenHandler) {
              handler.onPointerUp(event, input.getEventContext());
            }
            cubit.inputCubit.removePointer(pointer);
            _pointerKinds.remove(pointer);
            if (cubit.inputCubit.state.pointers.isEmpty) {
              _stylusButtonErasing = false;
              _handlerHandlesScaleGesture = null;
              cubit.toolCubit.resetReleaseHandler(
                input.bloc,
                cubit.rendererCubit,
              );
            }
          } else if (event is PointerCancelEvent) {
            _handlePointerCancel(event, input);
          }
          return true;
        }
      }
    }

    unawaited(
      _withInputLock(
        () => switch (event) {
          PointerDownEvent() => _handlePointerDown(event, input),
          PointerMoveEvent() => _handlePointerMove(event, input),
          PointerUpEvent() => _handlePointerUp(event, input),
          PointerCancelEvent() => _handlePointerCancel(event, input),
          _ => null,
        },
      ),
    );
    return true;
  }

  Future<void> _activateTemporaryEraser(_PointerInputContext input) async {
    final cubit = input.cubit;
    if (cubit.toolCubit.state.temporaryHandler is EraserHandler) return;
    final docState = input.state;
    final existingEraser = docState is DocumentLoadSuccess
        ? docState.info.tools.whereType<EraserTool>().firstOrNull
        : null;
    final eraserTool = existingEraser ?? Tool.eraser(mode: EraserMode.path);
    await cubit.toolCubit.changeTemporaryHandler(
      input.context,
      cubit,
      eraserTool,
      bloc: input.bloc,
      temporaryState: TemporaryState.removeAfterRelease,
      allowBake: false,
    );
  }

  void handlePointerHover(
    PointerHoverEvent event,
    _PointerInputContext input,
  ) {
    final cubit = input.cubit;
    if (_isStylusKind(event.kind)) {
      cubit.inputCubit.detectPen(true);
    } else {
      cubit.inputCubit.updateLastPosition(event.localPosition);
    }
    if (_hasStylusSideButton(event)) {
      if (!_hoverStylusButtonErasing &&
          input.getHandler() is! EraserHandler &&
          _activePointers.isEmpty) {
        _hoverStylusButtonErasing = true;
        unawaited(
          _withInputLock(() async {
            if (!_hoverStylusButtonErasing) return;
            await _activateTemporaryEraser(input);
            if (_context.mounted) {
              input.getHandler().onPointerHover(event, input.getEventContext());
            }
          }),
        );
        return;
      }
    } else if (event.kind == .stylus && _hoverStylusButtonErasing) {
      _hoverStylusButtonErasing = false;
      if (_activePointers.isEmpty) {
        cubit.toolCubit.resetTemporaryHandler(
          input.bloc,
          true,
          cubit.rendererCubit,
        );
      }
    }
    input.getHandler().onPointerHover(event, input.getEventContext());
  }

  Future<void> _handlePointerDown(
    PointerDownEvent event,
    _PointerInputContext input, {
    bool skipShortcuts = false,
  }) async {
    final generation = _inputGeneration;
    final cubit = input.cubit;
    final getHandler = input.getHandler;
    final getEventContext = input.getEventContext;
    if (!skipShortcuts && cubit.inputCubit.state.pointers.isEmpty) {
      _cameraRotationGesture = false;
      final keyboard = HardwareKeyboard.instance;
      if (event.kind != PointerDeviceKind.touch &&
          event.kind != PointerDeviceKind.trackpad &&
          _rotationShortcutPressed(keyboard) &&
          !cubit.isEditingText) {
        _settleSlide(cubit.transformCubit);
        _cameraRotationGesture = true;
        _handlerHandlesScaleGesture = false;
        _rotationDrag = (
          pointer: event.pointer,
          center: getEventContext().viewportSize.center(Offset.zero),
          previous: event.localPosition,
        );
        _pointerKinds[event.pointer] = event.kind;
        cubit.inputCubit.addPointer(event.pointer);
        cubit.inputCubit.setButtons(event.buttons);
        return;
      }
    }
    if (_cameraRotationGesture) return;
    if (_isStylusKind(event.kind) ||
        (!skipShortcuts && cubit.inputCubit.state.pointers.isEmpty)) {
      _settleSlide(cubit.transformCubit);
      if (!skipShortcuts && cubit.inputCubit.state.pointers.isEmpty) {
        _handlerHandlesScaleGesture = event.kind == .trackpad ? false : null;
      }
    }
    if (!skipShortcuts) {
      if (event.kind == .stylus || event.kind == .invertedStylus) {
        cubit.inputCubit.detectPen(true);
      }
      final result = _shortcutManager.pointerDown(
        event,
        input.context.read<SettingsCubit>().state.inputConfiguration,
        allowRepeatedTap: !getHandler().handlesRepeatedTap(
          event,
          getEventContext(),
        ),
      );
      if (result.releasedEvents.isNotEmpty) {
        await _replayPointerEvents(result.releasedEvents, input);
      }
      if (result.consumed) return;
    }

    _pointerKinds[event.pointer] = event.kind;
    cubit.inputCubit.addPointer(event.pointer);
    cubit.inputCubit.setButtons(event.buttons);
    final handler = getHandler();
    final eventContext = getEventContext();
    final ruler = RulerHandler.getInteractiveRuler(
      cubit.toolCubit.state,
      handler,
      event.localPosition,
      eventContext.viewportSize,
    );
    if (event.kind != .touch && ruler != null) {
      _ruler = ruler;
      _rulerPointer = event.pointer;
      ruler.beginTransform(event.localPosition);
      return;
    }
    final forceTouchPan =
        event.kind == .touch &&
        cubit.inputCubit.singleFingerTouchPanEnabled &&
        !cubit.isEditingText;
    if (_hasStylusSideButton(event)) {
      _stylusButtonErasing = true;
      _hoverStylusButtonErasing = false;
      await _activateTemporaryEraser(input);
    } else {
      if (_hoverStylusButtonErasing) {
        _hoverStylusButtonErasing = false;
        cubit.toolCubit.resetTemporaryHandler(
          input.bloc,
          true,
          cubit.rendererCubit,
        );
      }
      _stylusButtonErasing = false;
      final skipStylusToolChange =
          event.kind == .stylus &&
          (event.buttons & _kStylusSideButtonMask) == 0 &&
          !forceTouchPan &&
          handler is! GeneralHandHandler &&
          input.context.read<SettingsCubit>().state.inputConfiguration.pen ==
              const InputMapping(InputMapping.activeToolValue);
      if (!skipStylusToolChange &&
          (forceTouchPan || handler.canChange(event, eventContext))) {
        await _changeTemporaryTool(event.kind, event.buttons, input);
      }
    }
    if (!_isCurrentInput(generation)) return;
    if (forceTouchPan || _isTouchMoveGesture(cubit)) {
      _handlerHandlesScaleGesture = false;
      return;
    }
    if (_isHandlerGesture) {
      await getHandler().onPointerDown(event, eventContext);
    }
  }

  Future<void> _handlePointerMove(
    PointerMoveEvent event,
    _PointerInputContext input, {
    bool skipShortcuts = false,
  }) async {
    final generation = _inputGeneration;
    final cubit = input.cubit;
    if (_cameraRotationGesture) {
      final drag = _rotationDrag;
      if (drag == null || drag.pointer != event.pointer) return;
      final previous = drag.previous - drag.center;
      final current = event.localPosition - drag.center;
      // Angles are undefined at the pivot; rebase there instead of jumping.
      if (previous.distance > 4 && current.distance > 4) {
        final delta = atan2(
          previous.dx * current.dy - previous.dy * current.dx,
          previous.dx * current.dx + previous.dy * current.dy,
        );
        cubit.transformCubit.rotateConstrained(
          delta,
          cursor: drag.center,
          runtime: cubit,
        );
        _delayBakeUnlessSmooth(cubit.settingsCubit.state, input.delayBake);
      }
      _rotationDrag = (
        pointer: drag.pointer,
        center: drag.center,
        previous: event.localPosition,
      );
      cubit.inputCubit.updateLastPosition(event.localPosition);
      return;
    }
    if (!skipShortcuts) {
      final result = _shortcutManager.pointerMove(event);
      if (result.releasedEvents.isNotEmpty) {
        await _replayPointerEvents(result.releasedEvents, input);
      }
      if (result.consumed) return;
    }

    if (!_isCurrentInput(generation)) return;
    final renderObject = input.context.findRenderObject();
    if (kIsWeb &&
        (renderObject is! RenderBox ||
            !renderObject.paintBounds.contains(event.localPosition))) {
      return;
    }
    cubit.inputCubit.updateLastPosition(event.localPosition);
    final ruler = _ruler;
    if (ruler != null && event.kind != .touch) {
      ruler.transformWithPointerMove(input.getEventContext(), event);
      return;
    }
    if (_isTouchMoveGesture(cubit)) {
      return;
    }
    // Support pressing or releasing the S Pen side button mid-stroke.
    if (event.kind == .stylus) {
      if (_hasStylusSideButton(event)) {
        if (!_stylusButtonErasing && input.getHandler() is! EraserHandler) {
          await input.getHandler().resetInput(input.bloc);
          if (!_isCurrentInput(generation)) return;
          _stylusButtonErasing = true;
          await _activateTemporaryEraser(input);
          if (!_isCurrentInput(generation)) return;
        }
      } else if (_stylusButtonErasing) {
        _stylusButtonErasing = false;
        await input.getHandler().resetInput(input.bloc);
        if (!_isCurrentInput(generation)) return;
        cubit.toolCubit.resetTemporaryHandler(
          input.bloc,
          true,
          cubit.rendererCubit,
        );
        return;
      }
    }
    if (_isHandlerGesture) {
      await input.getHandler().onPointerMove(event, input.getEventContext());
    }
  }

  Future<void> _handlePointerUp(
    PointerUpEvent event,
    _PointerInputContext input, {
    bool skipShortcuts = false,
  }) async {
    final generation = _inputGeneration;
    final cubit = input.cubit;
    if (_cameraRotationGesture) {
      if (_rotationDrag?.pointer != event.pointer) return;
      _rotationDrag = null;
      cubit.inputCubit.removePointer(event.pointer);
      _pointerKinds.remove(event.pointer);
      cubit.inputCubit.removeButtons();
      input.delayBake();
      return;
    }
    if (!skipShortcuts) {
      if (_ruler != null) {
        _shortcutManager.pointerCancel(event);
      } else {
        final result = _shortcutManager.pointerUp(
          event,
          getConfiguration: () =>
              input.context.read<SettingsCubit>().state.inputConfiguration,
          onTriggered: (shortcutId, pointerEvent) => invokePointerShortcut(
            input.context,
            shortcutId,
            pointerEvent,
            cubit,
            input.getHandler,
            input.getEventContext,
          ),
          onFallback: (events) => unawaited(
            _withInputLock(() => _replayPointerEvents(events, input)),
          ),
        );
        if (result.releasedEvents.isNotEmpty) {
          await _replayPointerEvents(result.releasedEvents, input);
        }
        if (result.consumed) {
          return;
        }
      }
    }

    if (!_isCurrentInput(generation)) return;
    cubit.inputCubit.updateLastPosition(event.localPosition);
    final wasRulerInteraction = _ruler != null;
    _resetRulerInteraction();
    if (!wasRulerInteraction && _isHandlerGesture) {
      await input.getHandler().onPointerUp(event, input.getEventContext());
    }
    if (!_isCurrentInput(generation)) return;
    cubit.inputCubit.removePointer(event.pointer);
    _pointerKinds.remove(event.pointer);
    if (wasRulerInteraction) cubit.inputCubit.removeButtons();
    if (cubit.inputCubit.state.pointers.isEmpty) {
      _stylusButtonErasing = false;
      _handlerHandlesScaleGesture = null;
      cubit.toolCubit.resetReleaseHandler(input.bloc, cubit.rendererCubit);
    }
  }

  Future<void> _replayPointerEvents(
    List<PointerEvent> events,
    _PointerInputContext input,
  ) async {
    final generation = _inputGeneration;
    for (final event in events) {
      if (!_isCurrentInput(generation)) return;
      // The caller holds the lock; replay directly to avoid acquiring it twice.
      switch (event) {
        case PointerDownEvent():
          await _handlePointerDown(event, input, skipShortcuts: true);
        case PointerMoveEvent():
          await _handlePointerMove(event, input, skipShortcuts: true);
        case PointerUpEvent():
          await _handlePointerUp(event, input, skipShortcuts: true);
        default:
          break;
      }
    }
  }

  void _handlePointerCancel(
    PointerCancelEvent event,
    _PointerInputContext input,
  ) {
    final cubit = input.cubit;
    if (_cameraRotationGesture) {
      if (_rotationDrag?.pointer == event.pointer) _rotationDrag = null;
      cubit.inputCubit.removePointer(event.pointer);
      _pointerKinds.remove(event.pointer);
      cubit.inputCubit.removeButtons();
      return;
    }
    if (_shortcutManager.pointerCancel(event)) {
      return;
    }
    final handler = input.getHandler();
    if (handler is PenHandler) {
      handler.cancelPointer(event.pointer, input.bloc);
    }
    _resetRulerInteraction();
    cubit.inputCubit.removePointer(event.pointer);
    _pointerKinds.remove(event.pointer);
    cubit.inputCubit.removeButtons();
    if (cubit.inputCubit.state.pointers.isEmpty) {
      _stylusButtonErasing = false;
      _handlerHandlesScaleGesture = null;
      cubit.toolCubit.resetReleaseHandler(
        input.bloc,
        cubit.rendererCubit,
      );
    }
  }

  void _resetRulerInteraction() {
    _ruler?.endTransform();
    _ruler = null;
    _rulerPointer = null;
  }

  void _rebaseScaleGesture(ScaleUpdateDetails details) {
    _gesturePointerCount = details.pointerCount;
    _gestureScale = details.scale;
    _gestureRotation = details.rotation;
  }

  void _delayBakeUnlessSmooth(
    ButterflySettings settings,
    VoidCallback delayBake,
  ) {
    if (!settings.hasFlag('smoothNavigation')) delayBake();
  }

  Future<void> handleScaleStart(
    ScaleStartDetails details,
    _PointerInputContext input,
  ) {
    if (!_inputLock.locked &&
        !_cameraRotationGesture &&
        _handlerHandlesScaleGesture == false &&
        _ruler == null) {
      final bufferedEvents = _shortcutManager.cancelPendingClickShortcut();
      if (bufferedEvents.isEmpty) {
        _startScaleGesture(details, input);
        return Future.value();
      }
      return _withInputLock(() async {
        final generation = _inputGeneration;
        await _replayPointerEvents(bufferedEvents, input);
        if (!_isCurrentInput(generation)) return;
        _startScaleGesture(details, input);
      });
    }
    return _withInputLock(() async {
      final generation = _inputGeneration;

      if (_cameraRotationGesture) return;

      final bufferedEvents = _shortcutManager.cancelPendingClickShortcut();

      if (bufferedEvents.isNotEmpty) {
        await _replayPointerEvents(bufferedEvents, input);
      }

      if (!_isCurrentInput(generation)) return;

      _startScaleGesture(details, input);
    });
  }

  void _startScaleGesture(
    ScaleStartDetails details,
    _PointerInputContext input,
  ) {
    if (_scaleRejectedByStylus ||
        _isStylusBlockingTouch ||
        _rejectedTouchPointers.isNotEmpty) {
      return;
    }
    final cubit = input.cubit;
    final handler = input.getHandler();
    _gestureHandler = handler;
    final eventContext = input.getEventContext();

    _handlerHandlesScaleGesture ??= !_isTouchMoveGesture(cubit);

    if (_rulerPointer == null) {
      _ruler = RulerHandler.getInteractiveRuler(
        cubit.toolCubit.state,
        handler,
        details.localFocalPoint,
        eventContext.viewportSize,
      );
      _ruler?.beginTransform(details.localFocalPoint);
    }

    if (_ruler != null) {
      _handlerHandlesScaleGesture = false;
    } else if (_handlerHandlesScaleGesture != false) {
      _handlerHandlesScaleGesture = handler.onScaleStart(details, eventContext);
    } else {
      handler.onScaleStartAbort(details, eventContext);
    }

    if (!_isHandlerGesture && _ruler == null && !_cameraGestureActive) {
      _cameraGestureActive = true;
      cubit.rendererCubit.beginCameraInteraction();
    }

    _gestureScale = 1;
    _gestureRotation = 0;
    _gesturePointerCount = details.pointerCount;
  }

  Future<void> handleScaleUpdate(
    ScaleUpdateDetails details,
    _PointerInputContext input,
  ) {
    // Zero-latency synchronous fast path for camera pan/zoom when no async
    // tool transition is in flight.
    if (!_inputLock.locked &&
        !_cameraRotationGesture &&
        _handlerHandlesScaleGesture == false &&
        _ruler == null) {
      _applyScaleUpdate(details, input);
      return Future.value();
    }
    return handleGesture(() => _applyScaleUpdate(details, input));
  }

  void _applyScaleUpdate(
    ScaleUpdateDetails details,
    _PointerInputContext input,
  ) {
    if (_scaleRejectedByStylus ||
        _isStylusBlockingTouch ||
        _rejectedTouchPointers.isNotEmpty) {
      return;
    }
    final handler = _gestureHandler ?? input.getHandler();

    final ruler = _ruler;
    if (ruler != null) {
      if (_rulerPointer == null) {
        ruler.transformWithScaleUpdate(input.getEventContext(), details);
      }
      return;
    }
    if (_isHandlerGesture) {
      handler.onScaleUpdate(details, input.getEventContext());
      return;
    }

    final cubit = input.cubit;
    final settings = input.context.read<SettingsCubit>().state;
    // Explicit navigation tools must work even when touch navigation while
    // drawing is disabled, including a hand tool assigned to a pointer.
    if (handler is! GeneralHandHandler &&
        handler is! SelectHandler &&
        !cubit.inputCubit.singleFingerTouchPanEnabled &&
        !settings.inputGestures) {
      return;
    }

    if (details.pointerCount != _gesturePointerCount) {
      _rebaseScaleGesture(details);
      return;
    }

    final panSensitivity = settings.panGestureSensitivity;
    final rotationDelta = details.rotation - _gestureRotation;
    _gestureRotation = details.rotation;
    final scaleDelta = details.scale / _gestureScale;
    _gestureScale = details.scale;
    final isZoomDelta = (scaleDelta - 1).abs() > 0.0005;
    if (details.focalPointDelta.distanceSquared > 0.05) {
      cubit.rendererCubit.notifyPanInteraction();
    }
    if (isZoomDelta) {
      cubit.rendererCubit.notifyZoomInteraction();
    }
    cubit.transformCubit.transformGestureConstrained(
      panDelta:
          cubit.transformCubit.state.localToGlobalDelta(
            -details.focalPointDelta,
          ) *
          panSensitivity,
      rotationDelta: settings.rotateOnGesture
          ? rotationDelta * settings.rotationGestureSensitivity
          : 0,
      scaleDelta: isZoomDelta
          ? (scaleDelta - 1) * settings.zoomGestureSensitivity + 1
          : 1,
      cursor: details.localFocalPoint,
      runtime: cubit,
      bloc: input.bloc,
      currentArea: input.state.currentArea,
    );
    if (!cubit.rendererCubit.isCameraInteracting) {
      _delayBakeUnlessSmooth(settings, input.delayBake);
    }
  }

  Future<void> handleScaleEnd(
    ScaleEndDetails details,
    _PointerInputContext input,
  ) {
    if (!_inputLock.locked &&
        !_cameraRotationGesture &&
        _handlerHandlesScaleGesture == false &&
        _ruler == null) {
      _applyScaleEnd(details, input);
      return Future.value();
    }
    return handleGesture(() => _applyScaleEnd(details, input));
  }

  void _applyScaleEnd(
    ScaleEndDetails details,
    _PointerInputContext input,
  ) {
    if (_scaleRejectedByStylus ||
        _isStylusBlockingTouch ||
        _rejectedTouchPointers.isNotEmpty) {
      if (_cameraGestureActive) {
        _cameraGestureActive = false;
        input.cubit.rendererCubit.endCameraInteraction();
      }
      if (_activePointers.isEmpty &&
          _rejectedTouchPointers.isEmpty &&
          !_isStylusBlockingTouch) {
        _scaleRejectedByStylus = false;
      }
      _gestureHandler = null;
      return;
    }
    final cubit = input.cubit;
    if (_ruler != null) {
      _resetRulerInteraction();
      _handlerHandlesScaleGesture = null;
      _gestureHandler = null;
      cubit.inputCubit.removeButtons();
      return;
    }

    final isNavigation = !_isHandlerGesture;
    if (isNavigation && details.pointerCount > 0) return;

    (_gestureHandler ?? input.getHandler()).onScaleEnd(
      details,
      input.getEventContext(),
    );
    _gestureHandler = null;
    if (isNavigation) {
      final settings = input.context.read<SettingsCubit>().state;
      final sensitivity = settings.panGestureSensitivity;
      cubit.rendererCubit.notifyPanInteraction();
      cubit.rendererCubit.cancelDelayedBake();
      cubit.transformCubit.slideConstrained(
        cubit.transformCubit.state.localToGlobalDelta(
              details.velocity.pixelsPerSecond,
            ) *
            sensitivity,
        details.scaleVelocity * settings.zoomGestureSensitivity,
        runtime: cubit,
        currentArea: input.state.currentArea,
      );
      if (_cameraGestureActive) {
        _cameraGestureActive = false;
        cubit.rendererCubit.endCameraInteraction();
      }
      if (!cubit.rendererCubit.isCameraInteracting) {
        _delayBakeUnlessSmooth(settings, input.delayBake);
      }
    } else if (_cameraGestureActive) {
      _cameraGestureActive = false;
      cubit.rendererCubit.endCameraInteraction();
    }
    _resetRulerInteraction();
    cubit.inputCubit.removeButtons();
  }

  void handlePointerSignal(
    PointerSignalEvent event,
    _PointerInputContext input,
  ) {
    if (input.state is! DocumentLoadSuccess || event is! PointerScrollEvent) {
      return;
    }

    final settings = input.context.read<SettingsCubit>().state;
    final sensitivity = settings.scrollPanSensitivity;
    final cubit = input.cubit;
    final scrollDelta = event.scrollDelta * sensitivity;
    final keyboard = HardwareKeyboard.instance;

    if (!keyboard.isShiftPressed && keyboard.isControlPressed) {
      cubit.rendererCubit.notifyZoomInteraction();
      cubit.transformCubit.zoomConstrained(
        -(event.scrollDelta.dx + event.scrollDelta.dy / 2) *
                settings.zoomGestureSensitivity /
                100 +
            1,
        cursor: event.localPosition,
        runtime: cubit,
      );
    } else {
      final panDelta = keyboard.isShiftPressed
          ? Offset(scrollDelta.dy, scrollDelta.dx)
          : scrollDelta;
      cubit.rendererCubit.notifyPanInteraction();
      cubit.transformCubit.moveConstrained(
        cubit.transformCubit.state.localToGlobalDelta(panDelta),
        runtime: cubit,
        bloc: input.bloc,
        currentArea: input.state.currentArea,
      );
      if (event.size != 0) {
        cubit.rendererCubit.notifyZoomInteraction();
      }
      cubit.transformCubit.zoomConstrained(
        event.size * settings.zoomGestureSensitivity / -100 + 1,
        cursor: event.localPosition,
        runtime: cubit,
      );
    }
    if (!cubit.rendererCubit.isCameraInteracting) {
      _delayBakeUnlessSmooth(settings, input.delayBake);
    }
  }

  Future<void> _changeTemporaryTool(
    PointerDeviceKind kind,
    int buttons,
    _PointerInputContext input,
  ) async {
    final generation = _inputGeneration;
    final context = input.context;
    final cubit = input.cubit;
    final config = context.read<SettingsCubit>().state.inputConfiguration;
    cubit.toolCubit.resetDownHandler(input.bloc, cubit.rendererCubit);
    var mapping = config.getPointerMapping(kind, buttons);

    final pressedKeys = HardwareKeyboard.instance.logicalKeysPressed;
    int? holdShortcutKeyId;
    for (final shortcut in config.holdShortcuts) {
      if (pressedKeys.contains(LogicalKeyboardKey(shortcut.keyId))) {
        mapping = shortcut.mapping;
        holdShortcutKeyId = shortcut.keyId;
        break;
      }
    }
    _heldShortcutKeyId = holdShortcutKeyId;

    // 1-finger touch defaults to panning without drawing accidental ink
    if (kind == .touch &&
        holdShortcutKeyId == null &&
        cubit.inputCubit.singleFingerTouchPanEnabled) {
      cubit.toolCubit.changeTemporaryHandlerMove(cubit.rendererCubit);
      return;
    }

    // Stylus (S Pen) always writes/draws even if HandTool was active on toolbar
    if (kind == .stylus &&
        holdShortcutKeyId == null &&
        mapping == const InputMapping(InputMapping.activeToolValue) &&
        cubit.toolCubit.state.handler is GeneralHandHandler) {
      final docState = input.state;
      final penIndex = docState is DocumentLoadSuccess
          ? docState.info.tools.indexWhere((t) => t is PenTool)
          : -1;
      if (penIndex >= 0) {
        await cubit.toolCubit.changeTemporaryHandlerIndex(
          context,
          cubit,
          penIndex,
          temporaryState: TemporaryState.removeAfterRelease,
        );
      } else {
        await cubit.toolCubit.changeTemporaryHandler(
          context,
          cubit,
          Tool.pen(),
          temporaryState: TemporaryState.removeAfterRelease,
        );
      }
      return;
    }

    switch (mapping) {
      case InputMapping(preset: final preset?):
        if (preset == InputMappingDefault.eraserPreset) {
          await _activateTemporaryEraser(input);
          break;
        }
        final tool = await context.read<ButterflyFileSystem>().getToolPreset(
          preset,
        );
        if (!_isCurrentInput(generation) || tool == null) return;
        await cubit.toolCubit.changeTemporaryHandler(
          context,
          cubit,
          tool,
          bloc: input.bloc,
          temporaryState: preset == InputMappingDefault.eraserPreset
              ? TemporaryState.removeAfterRelease
              : TemporaryState.removeAfterClick,
          allowBake: preset != InputMappingDefault.eraserPreset,
        );
      case InputMapping(value: InputMapping.handToolValue):
        cubit.toolCubit.changeTemporaryHandlerMove(cubit.rendererCubit);
        return;
      case InputMapping(value: final index) when index >= 0:
        await cubit.toolCubit.changeTemporaryHandlerIndex(
          context,
          cubit,
          index,
          temporaryState: TemporaryState.removeAfterClick,
        );
      default:
        return;
    }
    if (!_isCurrentInput(generation)) return;
    if (holdShortcutKeyId != null &&
        !HardwareKeyboard.instance.logicalKeysPressed.contains(
          LogicalKeyboardKey(holdShortcutKeyId),
        ) &&
        (_heldShortcutKeyId == null ||
            _heldShortcutKeyId == holdShortcutKeyId)) {
      _releaseHoldShortcut();
    }
  }
}
