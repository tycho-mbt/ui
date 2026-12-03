// Theme tokens (dark / light ColorScheme + Typography + radii) injected via BuildContext.

///|
#derive(Eq, Debug)
pub(all) struct ColorScheme {
  is_dark : Bool
  background : @t2d.Color
  surface : @t2d.Color
  surface_variant : @t2d.Color
  primary : @t2d.Color
  on_primary : @t2d.Color
  secondary : @t2d.Color
  text_primary : @t2d.Color
  text_secondary : @t2d.Color
  border : @t2d.Color
  danger : @t2d.Color
}

///|
pub fn ColorScheme::dark() -> ColorScheme {
  {
    is_dark: true,
    background: @t2d.Color::from_rgba8(14, 17, 27),
    surface: @t2d.Color::from_rgba8(24, 30, 48),
    surface_variant: @t2d.Color::from_rgba8(36, 44, 68),
    primary: @t2d.Color::from_rgba8(72, 162, 255),
    on_primary: @t2d.Color::from_rgba8(255, 255, 255),
    secondary: @t2d.Color::from_rgba8(82, 224, 162),
    text_primary: @t2d.Color::from_rgba8(236, 242, 255),
    text_secondary: @t2d.Color::from_rgba8(152, 166, 198),
    border: @t2d.Color::from_rgba8(54, 66, 98),
    danger: @t2d.Color::from_rgba8(244, 78, 92),
  }
}

///|
pub fn ColorScheme::light() -> ColorScheme {
  {
    is_dark: false,
    background: @t2d.Color::from_rgba8(242, 245, 251),
    surface: @t2d.Color::from_rgba8(255, 255, 255),
    surface_variant: @t2d.Color::from_rgba8(229, 235, 247),
    primary: @t2d.Color::from_rgba8(32, 110, 232),
    on_primary: @t2d.Color::from_rgba8(255, 255, 255),
    secondary: @t2d.Color::from_rgba8(16, 168, 114),
    text_primary: @t2d.Color::from_rgba8(22, 28, 45),
    text_secondary: @t2d.Color::from_rgba8(96, 108, 134),
    border: @t2d.Color::from_rgba8(204, 214, 232),
    danger: @t2d.Color::from_rgba8(216, 48, 66),
  }
}

///|
pub(all) struct ThemeData {
  colors : ColorScheme
  font : @t2d.FontFace
  radius_sm : Float
  radius_md : Float
  radius_lg : Float
}

///|
pub fn ThemeData::dark(font? : @t2d.FontFace = @t2d.FontFace::builtin()) -> ThemeData {
  {
    colors: ColorScheme::dark(),
    font,
    radius_sm: (6.0 : Float),
    radius_md: (12.0 : Float),
    radius_lg: (18.0 : Float),
  }
}

///|
pub fn ThemeData::light(font? : @t2d.FontFace = @t2d.FontFace::builtin()) -> ThemeData {
  {
    colors: ColorScheme::light(),
    font,
    radius_sm: (6.0 : Float),
    radius_md: (12.0 : Float),
    radius_lg: (18.0 : Float),
  }
}
