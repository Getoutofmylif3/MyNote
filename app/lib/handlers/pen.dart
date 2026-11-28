part of 'handler.dart';

// This class represents the handler for the PenTool.
class PenHandler extends Handler<PenTool> with ColoredHandler {
  bool _hideCursorWhileDrawing = false;
  // Map to store the PenElements.
  final Map<int, PenElement> elements = {};
  final Map<int, List<PathPoint>> _elementPoints = {};
  final Map<int, PenRenderer> _liveRenderers = {};
  final List<PenElement> _submittedElements = [];
  // Map to store the last positions of each element.
  final Map<int, Offset> lastPosition = {};
  // List for shapeDetection
  final points = <Offset>[];
  // For control if the pointer has not moved
  bool isDrawing = false;
  int? _activePointer;
  PointerDeviceKind? _activePointerKind;
  // Timer to initiate shape detection after a period of inactivity
  Timer? _positionCheckTimer;
  // Variable to store the current position of the pointer
  Offset? lastPosit;
  Offset? localPos;

  static bool _isStylusKind(PointerDeviceKind kind) =>
      kind == .stylus || kind == .invertedStylus;

  PenHandler(super.data);

  /// Live in-progress stroke renderers repainted directly by ForegroundPainter
  /// via ChangeNotifier with zero Bloc emits or widget rebuilds.
  List<Renderer> get liveForegroundRenderers =>
      _liveRenderers.values.toList(growable: false);

  bool get hasPendingSubmissions => _submittedElements.isNotEmpty;

  @override
  bool get setupForegrounds =>
      data.property.paint is! SolidElementPaint ||
      data.property.fillPaint is! SolidElementPaint;

  // Create foregrounds for submitted strokes awaiting document handoff.
  // Active in-progress strokes render through [liveForegroundRenderers].
  @override
  List<Renderer> createForegrounds(
    EditorController editorController,
    NoteData document,
    DocumentPage page,
    DocumentInfo info, [
    Area? currentArea,
  ]) => _submittedElements
      .map(
        (e) => e.points.isNotEmpty
            ? PenRenderer(e.copyWith(id: createUniqueId()))
            : null,
      )
      .whereType<Renderer>()
      .toList();

  // Reset the input for the handler.
  @override
  void resetInput(DocumentBloc bloc) {
    submitElements(bloc, elements.keys.toList());
    _positionCheckTimer?.cancel();
    _positionCheckTimer = null;
    elements.clear();
    _elementPoints.clear();
    _liveRenderers.clear();
    lastPosition.clear();
    points.clear();
    lastPosit = null;
    _activePointer = null;
    _activePointerKind = null;
    isDrawing = false;
    bloc.editorController.toolCubit.notifyForegroundRepaint();
  }

  // Handle the pointer release event.
  @override
  void onPointerUp(PointerUpEvent event, EventContext context) {
    if (_activePointer != event.pointer) {
      final hadPointer = elements.remove(event.pointer) != null;
      _elementPoints.remove(event.pointer);
      _liveRenderers.remove(event.pointer);
      lastPosition.remove(event.pointer);
      if (hadPointer) {
        context.getEditorController().toolCubit.notifyForegroundRepaint();
      }
      return;
    }
    isDrawing = false;
    _activePointer = null;
    _activePointerKind = null;
    // Cancel the timer when the pointer is lifted, preventing shape detection
    _positionCheckTimer?.cancel();
    _positionCheckTimer = null;
    final prevLocal = lastPosition[event.pointer];
    final validEndPoint =
        event.localPosition.dx.isFinite &&
        event.localPosition.dy.isFinite &&
        (prevLocal == null || (event.localPosition - prevLocal).distance <= 120);
    if (validEndPoint) {
      addPoint(
        context.buildContext,
        event.pointer,
        event.localPosition,
        context.viewportSize,
        getPressureOfEvent(event),
        event.kind,
        refresh: false,
      );
    }
    lastPosition.remove(event.pointer);
    submitElements(context.getDocumentBloc(), [event.pointer]);
    points.clear();
    lastPosit = null;
  }

  DocumentBloc? _bloc;

  // Submit elements for processing and rendering.
  Future<void> submitElements(DocumentBloc bloc, List<int> indexes) async {
    _bloc = bloc;
    final elements = indexes
        .map((e) {
          final element = this.elements.remove(e);
          final points = _elementPoints.remove(e);
          _liveRenderers.remove(e);
          if (element == null) return null;
          return points == null
              ? element
              : element.copyWith(points: List<PathPoint>.of(points));
        })
        .nonNulls
        .toList();
    if (elements.isEmpty) {
      bloc.editorController.toolCubit.notifyForegroundRepaint();
      return;
    }
    _submittedElements.addAll(elements);
    lastPosition.removeWhere((key, value) => indexes.contains(key));
    bloc.editorController.toolCubit.notifyForegroundRepaint();
    bloc.add(
      ElementsCreated(
        elements,
        pageName: bloc.state.pageName,
        layer: bloc.state.currentLayer,
      ),
    );
    bloc.refresh(allowBake: false);
  }

  @override
  bool onRenderersCreated(DocumentPage page, List<Renderer> renderers) {
    if (_submittedElements.isEmpty) return false;
    final createdIds = renderers
        .map((renderer) => renderer.element)
        .whereType<PenElement>()
        .map((element) => element.id)
        .nonNulls
        .toSet();
    if (createdIds.isEmpty) return false;
    final previousLength = _submittedElements.length;
    _submittedElements.removeWhere((e) => createdIds.contains(e.id));
    return previousLength != _submittedElements.length;
  }

  @override
  void onRenderersReloaded(
    DocumentPage page,
    List<Renderer<PadElement>> renderers,
  ) {
    _submittedElements.clear();
  }

  @override
  void onDocumentUpdated(
    DocumentLoadSuccess state,
    DocumentLoadSuccess? oldState,
  ) {
    if (oldState != null && oldState.pageName != state.pageName) {
      _submittedElements.clear();
    }
  }

  @override
  void onDocumentRestored(DocumentBloc bloc) {
    if (_submittedElements.isEmpty) return;
    _submittedElements.clear();
    unawaited(bloc.refresh(allowBake: false));
  }

  @override
  Future<void> onViewportUpdated(
    CameraViewport currentViewport,
    CameraViewport newViewport,
  ) async {
    if (_submittedElements.isEmpty) return;
    final currentIds = {
      for (final renderer in currentViewport.bakedElements)
        ?renderer.element.id,
      for (final renderer in currentViewport.unbakedElements)
        ?renderer.element.id,
    };
    final newIds = {
      for (final renderer in newViewport.bakedElements) ?renderer.element.id,
      for (final renderer in newViewport.unbakedElements) ?renderer.element.id,
    };
    final previousLength = _submittedElements.length;
    _submittedElements.removeWhere(
      (element) =>
          currentIds.contains(element.id) && !newIds.contains(element.id),
    );
    if (previousLength == _submittedElements.length) return;
    await _bloc?.refresh(allowBake: false);
    if (elements.isEmpty && _submittedElements.isEmpty) {
      await _bloc?.delayedBake();
    }
  }

  // Add a point to the element.
  void addPoint(
    BuildContext context,
    int pointer,
    Offset localPos,
    Size viewportSize,
    double pressure,
    PointerDeviceKind kind, {
    bool refresh = true,
    bool shouldCreate = false,
    bool immediateRefresh = false,
  }) {
    final bloc = context.read<DocumentBloc>();
    final editorController = context.read<EditorController>();
    final transform = context.read<TransformCubit>().state;
    localPos = PointerManipulationHandler.calculatePointerPosition(
      editorController.toolCubit.state,
      localPos,
      viewportSize,
      transform,
    );
    final globalPos = transform.localToGlobal(localPos);
    if (!bloc.isInBounds(globalPos)) return;
    final state = bloc.state as DocumentLoadSuccess;
    final settings = context.read<SettingsCubit>().state;
    final penOnlyInput = editorController.inputCubit.effectivePenOnlyInput;
    final prevLocalPos = lastPosition[pointer];
    if (prevLocalPos != null) {
      if (prevLocalPos == localPos) return;
      if (refresh &&
          elements.containsKey(pointer) &&
          (localPos - prevLocalPos).distanceSquared < 1.25) {
        return;
      }
    }
    lastPosition[pointer] = localPos;
    if (penOnlyInput && (kind != .stylus && kind != .invertedStylus)) {
      return;
    }
    if (settings.ignorePressure == .always) {
      pressure = 1;
    }
    double zoom = data.zoomDependent ? transform.size : 1;
    final createNew = !elements.containsKey(pointer);
    if (createNew && !shouldCreate) return;
    final element = elements[pointer];
    final point = PathPoint.fromPoint(globalPos.toPoint(), pressure);
    late final PenElement updatedElement;
    if (element != null) {
      final points = _elementPoints[pointer] ?? element.points.toList();
      points.add(point);
      if (points.length == 2 && settings.ignorePressure == .first) {
        points[0] = points[0].copyWith(pressure: pressure);
      }
      _elementPoints[pointer] = points;
      updatedElement = element.copyWith(points: points);
      elements[pointer] = updatedElement;
    } else {
      final points = [point];
      _elementPoints[pointer] = points;
      updatedElement = PenElement(
        id: createUniqueId(),
        zoom: transform.size,
        combineId: data.combinePaths ? data.id : null,
        collection: state.currentCollection,
        property: data.property.copyWith(
          strokeWidth: data.property.strokeWidth / zoom,
        ),
        points: points,
      );
      elements[pointer] = updatedElement;
    }
    _liveRenderers[pointer] = PenRenderer(
      updatedElement.copyWith(
        points: List<PathPoint>.of(updatedElement.points),
      ),
    );
    if (refresh) {
      if (setupForegrounds) {
        unawaited(
          immediateRefresh
              ? bloc.refreshForegrounds()
              : bloc.delayedRefreshForegrounds(),
        );
      } else {
        editorController.toolCubit.notifyForegroundRepaint();
      }
    }
  }

  /// Cancels an aborted pointer (e.g. PointerCancelEvent) without leaving
  /// stale coordinates in elements, live renderers, or shape detection points.
  void cancelPointer(int pointer, DocumentBloc bloc) {
    elements.remove(pointer);
    _elementPoints.remove(pointer);
    _liveRenderers.remove(pointer);
    lastPosition.remove(pointer);
    if (_activePointer == pointer || elements.isEmpty) {
      _positionCheckTimer?.cancel();
      _positionCheckTimer = null;
      points.clear();
      lastPosit = null;
      _activePointer = null;
      _activePointerKind = null;
      isDrawing = false;
    }
    bloc.editorController.toolCubit.notifyForegroundRepaint();
  }

  // This function is called when the pointer is pressed down.
  @override
  void onPointerDown(PointerDownEvent event, EventContext context) {
    if (!event.localPosition.dx.isFinite || !event.localPosition.dy.isFinite) {
      return;
    }
    final cubit = context.getEditorController();
    if (cubit.inputCubit.moveEnabled && !_isStylusKind(event.kind)) {
      _positionCheckTimer?.cancel();
      _positionCheckTimer = null;
      elements.clear();
      _elementPoints.clear();
      _liveRenderers.clear();
      lastPosition.clear();
      points.clear();
      lastPosit = null;
      _activePointer = null;
      _activePointerKind = null;
      isDrawing = false;
      cubit.toolCubit.notifyForegroundRepaint();
      context.refreshForegrounds();
      return;
    }
    if (_activePointer != null && _activePointer != event.pointer) {
      if (_isStylusKind(event.kind) &&
          !_isStylusKind(_activePointerKind ?? .touch)) {
        cancelPointer(_activePointer!, context.getDocumentBloc());
      } else {
        return;
      }
    }
    cubit.rendererCubit.cancelDelayedBake();
    _positionCheckTimer?.cancel();
    _positionCheckTimer = null;
    points
      ..clear()
      ..add(event.localPosition);
    lastPosit = event.localPosition;
    _activePointer = event.pointer;
    _activePointerKind = event.kind;
    isDrawing = true;
    _hideCursorWhileDrawing = context.getSettings().hideCursorWhileDrawing;
    elements.remove(event.pointer);
    _elementPoints.remove(event.pointer);
    _liveRenderers.remove(event.pointer);
    lastPosition.remove(event.pointer);
    addPoint(
      context.buildContext,
      event.pointer,
      event.localPosition,
      context.viewportSize,
      getPressureOfEvent(event),
      event.kind,
      shouldCreate: true,
      immediateRefresh: true,
    );
  }

  @override
  void onPointerMove(PointerMoveEvent event, EventContext context) {
    if (!isDrawing || _activePointer != event.pointer) return;
    if (!event.localPosition.dx.isFinite || !event.localPosition.dy.isFinite) {
      return;
    }
    changeStartedDrawing(context);
    // Check if the pointer has not moved
    if (lastPosit == event.localPosition) return;
    // Update the current position with the new position of the pointer
    lastPosit = event.localPosition;
    // Cancel any existing timer
    _positionCheckTimer?.cancel();
    // Start a new timer that will call the shape detection after a delay by data.shapeDetectionTime
    _positionCheckTimer = Timer(
      Duration(milliseconds: (data.shapeDetectionTime * 1000).round()),
      () {
        _tickShapeDetection(event.pointer, context, event.localPosition);
      },
    );
    // Call the addPoint function to add a point to the current brush stroke.
    addPoint(
      context.buildContext,
      event.pointer,
      event.localPosition,
      context.viewportSize,
      getPressureOfEvent(event),
      event.kind,
    );
    points.add(event.localPosition);
  }

  void showMessage(EventContext context, String recognizedShape) {
    // show SnackBar with recognized shape
    ScaffoldMessenger.of(context.buildContext).showSnackBar(
      SnackBar(
        width: MediaQuery.sizeOf(context.buildContext).width * 0.1,
        behavior: SnackBarBehavior.floating,
        content: Text(textAlign: .center, recognizedShape),
        duration: const Duration(milliseconds: 300),
      ),
    );
  }

  // Detects shapes and draws them
  void _tickShapeDetection(
    int pointer,
    EventContext context,
    Offset localPosition,
  ) {
    if (!data.shapeDetectionEnabled || _activePointer != pointer) return;
    final element = elements[pointer];
    if (element == null || points.length > 600 || points.isEmpty) {
      return;
    }

    final transform = context.getCameraTransform();
    final creationTransform = CameraTransform(
      transform.pixelRatio,
      transform.position.rotate(Offset.zero, transform.rotation),
      transform.size,
    );
    final state = context.getState();
    final currentCollection = state!.currentCollection;
    final highlighter = isHighlighterTool(data);

    // Create recognizeUnistroke
    final recognized = recognizeUnistroke(points);
    if (!highlighter && recognized == null) {
      return;
    }

    PenElement buildStraightHighlighterLine() {
      final shapeZoom = data.zoomDependent ? transform.size : 1.0;
      final startGlobal = element.points.length >= 2
          ? Offset(element.points.first.x, element.points.first.y)
          : transform.localToGlobal(points.first);
      final endGlobal = element.points.length >= 2
          ? Offset(element.points.last.x, element.points.last.y)
          : transform.localToGlobal(points.last);
      const steps = 16;
      final straightPoints = [
        for (var i = 0; i <= steps; i++)
          PathPoint.fromPoint(
            Offset.lerp(startGlobal, endGlobal, i / steps)!.toPoint(),
            1.0,
          ),
      ];
      return PenElement(
        id: createUniqueId(),
        zoom: transform.size,
        combineId: data.combinePaths ? data.id : null,
        collection: currentCollection,
        property: data.property.copyWith(
          strokeWidth: data.property.strokeWidth / shapeZoom,
          thinning: 0.0,
        ),
        points: straightPoints,
      );
    }

    PadElement? shapeElement;
    if (highlighter) {
      // Highlighter Draw & Hold always straightens into a crisp straight PenElement
      // rendered with PenRenderer's BlendMode.multiply so PDF text stays sharp.
      if (points.length >= 2 && (points.last - points.first).distance >= 8) {
        shapeElement = buildStraightHighlighterLine();
        showMessage(context, AppLocalizations.of(context.buildContext).line);
      }
    } else {
      switch (recognized!.name) {
        case .line:
          double startX = points.first.dx;
          double startY = points.first.dy;
          double endX = points.last.dx;
          double endY = points.last.dy;

          Point<double> firstPosition = Point(startX, startY);
          Point<double> secondPosition = Point(endX, endY);

          // Convert coordinates from the document coordinate system to the view coordinate system
          Offset firstPositionInView = creationTransform.localToGlobal(
            firstPosition.toOffset(),
          );
          Offset secondPositionInView = creationTransform.localToGlobal(
            secondPosition.toOffset(),
          );

          final shapeZoom = data.zoomDependent ? transform.size : 1.0;
          // Create new shape element
          shapeElement = PadElement.shape(
            id: createUniqueId(),
            firstPosition: firstPositionInView.toPoint(),
            secondPosition: secondPositionInView.toPoint(),
            property: ShapeProperty(
              shape: const LineShape(),
              paint: data.property.paint,
              strokeWidth: data.property.strokeWidth / shapeZoom,
            ),
            collection: currentCollection,
          );

          // Show dialog
          showMessage(context, AppLocalizations.of(context.buildContext).line);
        case .circle:
          // Calculate the center of the circle as the average of the points
          double centerX =
              points.map((p) => p.dx).reduce((a, b) => a + b) / points.length;
          double centerY =
              points.map((p) => p.dy).reduce((a, b) => a + b) / points.length;
          Offset center = .new(centerX, centerY);

          // Calculate the radius as the average of the distances of the points from the center
          double radius =
              points.map((p) => (p - center).distance).reduce((a, b) => a + b) /
              points.length;

          Point<double> firstPosition = Point<double>(
            center.dx - radius,
            center.dy - radius,
          );
          Point<double> secondPosition = Point<double>(
            center.dx + radius,
            center.dy + radius,
          );

          // Convert coordinates from the document coordinate system to the view coordinate system
          Offset firstPositionInView = creationTransform.localToGlobal(
            firstPosition.toOffset(),
          );
          Offset secondPositionInView = creationTransform.localToGlobal(
            secondPosition.toOffset(),
          );

          // Create new ShapeElement
          shapeElement = PadElement.shape(
            id: createUniqueId(),
            firstPosition: firstPositionInView.toPoint(),
            secondPosition: secondPositionInView.toPoint(),
            property: ShapeProperty(
              shape: const CircleShape(),
              paint: data.property.paint,
              strokeWidth: data.property.strokeWidth,
            ),
            collection: currentCollection,
          );

          // Show dialog
          showMessage(
            context,
            AppLocalizations.of(context.buildContext).circle,
          );
        case .rectangle:
          double minX = points.map((p) => p.dx).reduce(min);
          double maxX = points.map((p) => p.dx).reduce(max);
          double minY = points.map((p) => p.dy).reduce(min);
          double maxY = points.map((p) => p.dy).reduce(max);

          Point<double> firstPosition = Point(minX, minY);
          Point<double> secondPosition = Point(maxX, maxY);

          // Convert coordinates from the document coordinate system to the view coordinate system
          Offset firstPositionInView = creationTransform.localToGlobal(
            firstPosition.toOffset(),
          );
          Offset secondPositionInView = creationTransform.localToGlobal(
            secondPosition.toOffset(),
          );

          // Create new ShapeElement
          shapeElement = PadElement.shape(
            id: createUniqueId(),
            firstPosition: firstPositionInView.toPoint(),
            secondPosition: secondPositionInView.toPoint(),
            property: ShapeProperty(
              shape: const RectangleShape(),
              paint: data.property.paint,
              strokeWidth: data.property.strokeWidth,
            ),
            collection: currentCollection,
          );
        case .triangle:
          double minX = points.map((p) => p.dx).reduce(min);
          double maxX = points.map((p) => p.dx).reduce(max);
          double minY = points.map((p) => p.dy).reduce(min);
          double maxY = points.map((p) => p.dy).reduce(max);

          Point<double> firstPosition = Point(minX, minY);
          Point<double> secondPosition = Point(maxX, maxY);

          // Convert coordinates from the document coordinate system to the view coordinate system
          Offset firstPositionInView = creationTransform.localToGlobal(
            firstPosition.toOffset(),
          );
          Offset secondPositionInView = creationTransform.localToGlobal(
            secondPosition.toOffset(),
          );

          // Create new ShapeElement
          shapeElement = PadElement.shape(
            id: createUniqueId(),
            firstPosition: firstPositionInView.toPoint(),
            secondPosition: secondPositionInView.toPoint(),
            property: ShapeProperty(
              shape: const TriangleShape(),
              paint: data.property.paint,
              strokeWidth: data.property.strokeWidth,
            ),
            collection: currentCollection,
          );
        default:
      }
    }
    if (shapeElement != null) {
      // Add element on document
      final created = shapeElement is PenElement
          ? shapeElement
          : orientCreatedElement(shapeElement, transform.rotation);
      final bloc = context.getDocumentBloc();
      bloc.add(
        ElementsCreated(
          [created],
          pageName: context.getState()?.pageName,
          layer: context.getState()?.currentLayer,
        ),
      );

      elements.clear();
      _elementPoints.clear();
      _liveRenderers.clear();
      lastPosition.clear();
      lastPosit = null;
      _activePointer = null;
      _activePointerKind = null;
      isDrawing = false;
      context.getEditorController().toolCubit.notifyForegroundRepaint();
      context.refreshForegrounds();
      unawaited(bloc.delayedBake());
    }
    // Reset the points list for the next shape detection
    points.clear();
  }

  @override
  void onScaleStartAbort(ScaleStartDetails details, EventContext context) {
    final hadActive =
        elements.isNotEmpty || _liveRenderers.isNotEmpty || points.isNotEmpty;
    _positionCheckTimer?.cancel();
    _positionCheckTimer = null;
    elements.clear();
    _elementPoints.clear();
    _liveRenderers.clear();
    points.clear();
    lastPosition.clear();
    lastPosit = null;
    _activePointer = null;
    _activePointerKind = null;
    isDrawing = false;
    if (hadActive) {
      context.getEditorController().toolCubit.notifyForegroundRepaint();
      context.refresh(allowBake: false);
    }
  }

  @override
  void dispose(DocumentBloc bloc) {
    _positionCheckTimer?.cancel();
    _positionCheckTimer = null;
    elements.clear();
    _elementPoints.clear();
    _liveRenderers.clear();
    _submittedElements.clear();
    lastPosition.clear();
    points.clear();
    _activePointer = null;
    _activePointerKind = null;
    isDrawing = false;
    lastPosit = null;
    _bloc = null;
    bloc.editorController.toolCubit.notifyForegroundRepaint();
  }

  @override
  SRGBColor getColor() => data.property.paint.previewColor;

  @override
  PenTool setColor(SRGBColor color) => data.copyWith(
    property: data.property.copyWith(
      paint: ElementPaint.solid(
        color: color.withValues(a: getColor().a),
        blur: data.property.paint.blur,
      ),
    ),
  );

  @override
  double getStrokeWidth() => data.property.strokeWidth;

  @override
  PenTool setStrokeWidth(double width) =>
      data.copyWith(property: data.property.copyWith(strokeWidth: width));

  @override
  MouseCursor get cursor => (_hideCursorWhileDrawing && elements.isNotEmpty)
      ? SystemMouseCursors.none
      : SystemMouseCursors.precise;

  @override
  Map<String, RendererState> get rendererStates => Map.fromEntries(
    _submittedElements.map((e) => MapEntry(e.id!, RendererState.hidden)),
  );
}
