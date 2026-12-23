part of '../view.dart';

class _ViewportCanvas extends StatefulWidget {
  const _ViewportCanvas({
    super.key,
    required this.rendererState,
    required this.documentState,
    required this.viewportSize,
    required this.delayBake,
  });

  final RendererRuntimeState rendererState;
  final DocumentLoaded documentState;
  final Size viewportSize;
  final VoidCallback delayBake;

  @override
  State<_ViewportCanvas> createState() => _ViewportCanvasState();
}

class _ViewportCanvasState extends State<_ViewportCanvas>
    with TickerProviderStateMixin {
  static const _slideCurve = Curves.easeOutCubic;

  late final AnimationController _animationController;
  late final PageStrip _strip;
  late final PageEffects _effects;
  Animation<Offset>? _positionAnimation;
  Animation<double>? _sizeAnimation;
  int _slideAnimationId = 0;
  DateTime? _friction;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(vsync: this);
    final bloc = context.read<DocumentBloc>();
    final controller = context.read<EditorController>();
    _effects = PageEffects(
      this,
      (effect) =>
          mounted &&
          motion(context, 1) != Duration.zero &&
          effect.isOn(controller.settingsCubit.state),
    );
    _strip = PageStrip(bloc, controller)
      ..effects = _effects
      ..viewport = widget.viewportSize
      ..pixelRatio = controller.transformCubit.state.pixelRatio
      ..update(bloc.state);
    controller.transformCubit.strip = _strip;
    // Draw the neighbours once the page itself is there.
    _strip.moved(controller.transformCubit.state);
  }

  @override
  void didUpdateWidget(_ViewportCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    _strip
      ..viewport = widget.viewportSize
      ..pixelRatio = MediaQuery.devicePixelRatioOf(context);
    if (!identical(oldWidget.documentState, widget.documentState) ||
        oldWidget.viewportSize != widget.viewportSize) {
      _strip.update(widget.documentState);
    }
  }

  @override
  void dispose() {
    final transform = _strip.controller.transformCubit;
    if (transform.strip == _strip) transform.strip = null;
    _strip.dispose();
    _effects.dispose();
    _animationController.dispose();
    super.dispose();
  }

  void settleSlide(TransformCubit transformCubit) {
    final transform = transformCubit.state;
    if (transform.friction == null) return;
    final settled = _visibleTransform(transform);
    transformCubit.teleport(settled.position, settled.size, settled.rotation);
  }

  void _clearSlideAnimation() {
    _slideAnimationId++;
    _animationController.stop();
    _positionAnimation = null;
    _sizeAnimation = null;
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
      return;
    }

    _animationController.duration = Duration(milliseconds: durationMs);
    unawaited(
      _animationController.forward(from: 0).then((_) {
        if (!mounted || slideAnimationId != _slideAnimationId) return;
        widget.delayBake();
      }),
    );
  }

  CameraTransform _visibleTransform(CameraTransform transform) =>
      transform.withFrictionless(
        _positionAnimation?.value ?? Offset.zero,
        _sizeAnimation?.value ?? 0,
      );

  bool _isLoading(DocumentLoaded state) {
    final rendered = context.read<RendererCubit>().renderedPage;
    return rendered != null && rendered != state.pageName;
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.documentState;
    final hasBackdrop =
        (Look.of(context)?.kit.backdrop ?? Backdrop.plain) != Backdrop.plain;
    PenRenderer.glows = context.select<SettingsCubit, bool>(
      (e) => PageEffect.glow.isOn(e.state),
    );
    return BlocListener<TransformCubit, CameraTransform>(
      listener: (_, transform) {
        if (_friction != transform.friction?.lastUpdate) {
          _friction = transform.friction?.lastUpdate;
          _handleSlideAnimation(transform);
        }
        _strip.moved(transform);
      },
      child: BlocBuilder<TransformCubit, CameraTransform>(
        builder: (context, transform) => AnimatedBuilder(
          animation: _animationController,
          builder: (context, _) {
            final visibleTransform = _visibleTransform(transform);
            return Stack(
              children: [
                Positioned.fill(
                  child: BackdropGround(
                    ground: hasBackdrop
                        ? ColorScheme.of(context).surfaceContainerHighest
                        : ColorScheme.of(context).surfaceDim,
                  ),
                ),
                RepaintBoundary(
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: ViewPainter(
                      state.data,
                      state.page,
                      state.info,
                      repaint: Listenable.merge([
                        context.read<RendererCubit>().repaint,
                        _strip,
                      ]),
                      clearDesk: hasBackdrop,
                      strip: _strip.active ? _strip : null,
                      loading: _strip.active && _isLoading(state),
                      cameraViewport: widget.rendererState.cameraViewport,
                      transform: visibleTransform,
                      invisibleLayers: state.invisibleLayers,
                      currentArea: state.currentArea,
                      colorScheme: ColorScheme.of(context),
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
                  builder: (context, toolState) => RepaintBoundary(
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: ForegroundPainter(
                        toolState.getAllForegrounds(),
                        state.data,
                        state.page,
                        state.info,
                        ColorScheme.of(context),
                        visibleTransform,
                        toolState.selection,
                        state.settingsCubit.state.navigatorPosition,
                        widget.rendererState.cameraViewport.visibleElements,
                      ),
                      willChange: true,
                    ),
                  ),
                ),
                IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: PageEffectsPainter(_effects, visibleTransform),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
