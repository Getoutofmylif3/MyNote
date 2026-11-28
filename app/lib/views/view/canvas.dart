part of '../view.dart';

class _ViewportCanvas extends StatefulWidget {
  const _ViewportCanvas({
    super.key,
    required this.viewportSize,
    required this.documentState,
    required this.bake,
    required this.delayBake,
  });

  final Size viewportSize;
  final DocumentLoaded documentState;
  final VoidCallback bake;
  final VoidCallback delayBake;

  @override
  State<_ViewportCanvas> createState() => _ViewportCanvasState();
}

class _ViewportCanvasState extends State<_ViewportCanvas>
    with SingleTickerProviderStateMixin {
  static const _slideCurve = Curves.easeOutCubic;

  late final AnimationController _animationController;
  Animation<Offset>? _positionAnimation;
  Animation<double>? _sizeAnimation;
  FrictionState? _animatedFriction;
  int _slideAnimationId = 0;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(vsync: this);
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  void settleSlide(TransformCubit transformCubit) {
    final transform = transformCubit.state;
    if (transform.friction == null) {
      _clearSlideAnimation();
      return;
    }
    final settled = _visibleTransform(transform);
    _clearSlideAnimation();
    transformCubit.teleport(settled.position, settled.size, settled.rotation);
  }

  void _clearSlideAnimation() {
    _slideAnimationId++;
    _animationController.stop();
    _positionAnimation = null;
    _sizeAnimation = null;
    _animatedFriction = null;
  }

  void _handleSlideAnimation(CameraTransform transform) {
    final friction = transform.friction;
    if (friction == null) {
      _clearSlideAnimation();
      return;
    }

    final slideAnimationId = ++_slideAnimationId;
    final curve = CurvedAnimation(
      parent: _animationController,
      curve: _slideCurve,
    );
    _animatedFriction = friction;
    _positionAnimation = Tween<Offset>(
      begin: friction.beginOffset - (_positionAnimation?.value ?? Offset.zero),
      end: .zero,
    ).animate(curve);
    _sizeAnimation = Tween<double>(
      begin: friction.beginSize - (_sizeAnimation?.value ?? 0),
      end: 0,
    ).animate(curve);

    final previousDurationMs =
        _animationController.duration?.inMilliseconds ?? 0;
    final remainingDurationMs = _animationController.isAnimating
        ? ((1 - _animationController.value) * previousDurationMs).round()
        : 0;
    final durationMs = remainingDurationMs + (friction.duration * 1000).round();
    if (durationMs <= 0) {
      _clearSlideAnimation();
      context.read<TransformCubit>().teleport(
        transform.position,
        transform.size,
        transform.rotation,
      );
      return;
    }

    _animationController.duration = Duration(milliseconds: durationMs);
    unawaited(
      _animationController.forward(from: 0).then((_) {
        if (!mounted || slideAnimationId != _slideAnimationId) return;
        // Clear TransformCubit's friction state once the fling finishes so
        // isCameraInteracting returns false and PDFs sharpen immediately.
        settleSlide(context.read<TransformCubit>());
        widget.delayBake();
      }),
    );
  }

  CameraTransform _visibleTransform(CameraTransform transform) {
    final friction = transform.friction;
    if (friction == null) return transform;
    if (!identical(friction, _animatedFriction)) {
      return transform.withFrictionless(
        friction.beginOffset,
        friction.beginSize,
      );
    }
    return transform.withFrictionless(
      _positionAnimation?.value ?? friction.beginOffset,
      _sizeAnimation?.value ?? friction.beginSize,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.documentState;
    final notebookConfig = context
        .select<SettingsCubit, ({bool enabled, bool showFrameInCanvas})>(
          (cubit) => (
            enabled: cubit.state.notebookMode,
            showFrameInCanvas: cubit.state.showNotebookFrameInCanvas,
          ),
        );
    final notebookArea = findNotebookPageArea(state.page);

    final transformCubit = context.read<TransformCubit>();
    final rendererCubit = context.read<RendererCubit>();
    final toolCubit = context.read<ToolCubit>();
    final viewRepaint = Listenable.merge([
      rendererCubit.repaint,
      transformCubit.repaint,
      _animationController,
    ]);
    final foregroundRepaint = Listenable.merge([
      toolCubit.foregroundRepaint,
      transformCubit.repaint,
      _animationController,
    ]);
    CameraTransform currentTransform() =>
        _visibleTransform(transformCubit.state);

    final isNotebookFramed = notebookConfig.enabled && notebookArea != null;
    final showCanvasGuide =
        !notebookConfig.enabled &&
        notebookConfig.showFrameInCanvas &&
        notebookArea != null;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backdropColor = isNotebookFramed
        ? (isDark ? const Color(0xFF121212) : const Color(0xFFF2F4F7))
        : ColorScheme.of(context).surfaceDim;

    return BlocListener<TransformCubit, CameraTransform>(
      listenWhen: (previous, current) =>
          previous.friction?.lastUpdate != current.friction?.lastUpdate,
      listener: (_, transform) => _handleSlideAnimation(transform),
      child: BlocBuilder<RendererCubit, RendererRuntimeState>(
        buildWhen: (previous, current) =>
            previous.cameraViewport != current.cameraViewport ||
            previous.rendererStates != current.rendererStates ||
            previous.temporaryRendererStates != current.temporaryRendererStates,
        builder: (context, rendererState) {
          final realSize =
              rendererState.cameraViewport.viewportSize ??
              rendererState.cameraViewport.toRealSize();
          final viewportMatches =
              (realSize.width - widget.viewportSize.width).abs() < 2 &&
              (realSize.height - widget.viewportSize.height).abs() < 2;
          if (state is DocumentLoadSuccess && !viewportMatches) {
            widget.bake();
          }

          return Stack(
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: ViewPainter(
                    state.data,
                    state.page,
                    state.info,
                    repaint: viewRepaint,
                    cameraViewport: rendererState.cameraViewport,
                    transformProvider: currentTransform,
                    invisibleLayers: state.invisibleLayers,
                    currentArea: state.currentArea,
                    colorScheme: ColorScheme.of(context),
                    notebookPageRect: notebookArea?.rect,
                    isNotebookFramed: isNotebookFramed,
                    showCanvasGuide: showCanvasGuide,
                    isDark: isDark,
                    backdropColor: backdropColor,
                  ),
                  isComplex: true,
                ),
              ),
              BlocBuilder<ToolCubit, ToolRuntimeState>(
                buildWhen: (previous, current) =>
                    previous.foregrounds != current.foregrounds ||
                    previous.temporaryForegrounds !=
                        current.temporaryForegrounds ||
                    previous.toggleableForegrounds !=
                        current.toggleableForegrounds ||
                    previous.networkingForegrounds !=
                        current.networkingForegrounds ||
                    previous.selection != current.selection,
                builder: (context, toolState) {
                  return RepaintBoundary(
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: ForegroundPainter(
                        toolState.getAllForegrounds(),
                        state.data,
                        state.page,
                        state.info,
                        ColorScheme.of(context),
                        const CameraTransform(),
                        toolState.selection,
                        state.settingsCubit.state.navigatorPosition,
                        foregroundRepaint,
                        toolCubit.getLiveForegrounds,
                        currentTransform,
                      ),
                      willChange: true,
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}
