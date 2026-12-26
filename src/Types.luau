--!strict

export type ControlType =
	"Toggle"
	| "Slider"
	| "Dropdown"
	| "Input"
	| "KeyPicker"
	| "ColorPicker"

export type ControlObject<T> = {
	Type: ControlType,
	Idx: string,
	Value: T,
	Default: T,
	Ignore: boolean?,
	Changed: ((value: T) -> ())?,
	SetValue: (self: ControlObject<T>, newValue: T, ...any) -> (),
	OnChanged: (self: ControlObject<T>, callback: (value: T) -> ()) -> (),
	SetVisible: ((self: ControlObject<T>, visible: boolean) -> ())?,
}

export type ThemeTokens = {
	BgCanvas: Color3,
	BgSidebar: Color3,
	BgSurface: Color3,
	BgElevated: Color3,
	BgHover: Color3,
	BorderSubtle: Color3,
	BorderStrong: Color3,
	TextPrimary: Color3,
	TextSecondary: Color3,
	TextMuted: Color3,
	TextOnAccent: Color3,
	AccentPrimary: Color3,
	AccentHover: Color3,
	StatusSuccess: Color3,
	StatusWarning: Color3,
	StatusDanger: Color3,
}

export type InputMode = "Auto" | "Desktop" | "Touch"
export type ResolvedInputMode = "Desktop" | "Touch"
export type LayoutMode = "Auto" | "Desktop" | "Compact" | "Mobile"
export type ResolvedLayoutMode = "Desktop" | "Compact" | "Mobile"
export type DensityMode = "Auto" | "Compact" | "Touch"
export type ResolvedDensityMode = "Compact" | "Touch"
export type MobileToggleMode = "Auto" | "Always" | "Never"
export type ActionDockMode = "Auto" | "Always" | "Never"
export type ActionDockOrientation = "Horizontal" | "Vertical"
export type ActionDockLayout = "Dock" | "Floating"

export type ActionDockConfig = {
	Enabled: (boolean | ActionDockMode)?,
	Layout: ActionDockLayout?,
	Locked: boolean?,
	Orientation: ActionDockOrientation?,
	Position: UDim2?,
	ButtonPositions: { [string]: UDim2 }?,
	Draggable: boolean?,
	ShowMode: boolean?,
	Lowercase: boolean?,
	ButtonHeight: number?,
	MinButtonWidth: number?,
	Spacing: number?,
	TextSize: number?,
	FontRole: FontRole?,
	AccentColor: Color3?,
	OnPositionChanged: ((position: UDim2) -> ())?,
	OnButtonPositionChanged: ((idx: string, position: UDim2) -> ())?,
}

export type DensityMetrics = {
	rowMinHeight: number,
	boxMinHeight: number,
	sliderCompactHeight: number,
	sliderFullHeight: number,
	dropdownOptionMinHeight: number,
	scrollBarThickness: number,
	columnGap: number,
}

export type ResponsiveConfig = {
	LayoutMode: LayoutMode?,
	Density: DensityMode?,
	SingleColumnBreakpoint: number?,
	CompactSidebarWidth: number?,
	HideSidebarLabelsOnMobile: boolean?,
	SafeAreaPadding: boolean?,
}

export type MobileToggleConfig = {
	Enabled: (boolean | MobileToggleMode)?,
	Text: string?,
	Icon: string?,
	IconColor: Color3?,
	ShowDot: boolean?,
	DotColor: Color3?,
	AccentColor: Color3?,
	Position: UDim2?,
	Size: Vector2?,
	CornerRadius: number?,
	Draggable: boolean?,
	SnapToEdge: boolean?,
	HideWhenOpen: boolean?,
	Lowercase: boolean?,
	TextSize: number?,
	FontRole: FontRole?,
	OnPositionChanged: ((position: UDim2) -> ())?,
	OnToggle: ((isOpen: boolean) -> ())?,
}

export type NotificationPosition = "TopLeft" | "TopRight" | "BottomLeft" | "BottomRight"

export type SearchConfig = {
	Visible: boolean?,
	Width: number?,
	Height: number?,
	Placeholder: string?,
	Icon: string?,
	TextSize: number?,
	FontRole: FontRole?,
	ShowShortcutBadge: boolean?,
	ShortcutKey: (Enum.KeyCode | boolean)?,
	ShortcutModifier: (Enum.KeyCode | boolean)?,
	ShortcutText: string?,
	ClearButton: boolean?,
	AutoSwitchTab: boolean?,
	OnSearch: ((query: string, matchCount: number) -> ())?,
}

export type WindowConfig = {
	Title: string?,
	Subtitle: string?,
	Size: (Vector2 | UDim2)?,
	MinSize: Vector2?,
	Position: UDim2?,
	Parent: Instance?,
	Center: boolean?,
	AutoShow: boolean?,
	SidebarWidth: number?,
	ToggleKey: Enum.KeyCode?,
	FooterText: string?,
	LogoIcon: string?,
	ShowLogo: boolean?,
	CompactSliders: boolean?,
	BackdropDim: boolean?,
	SearchIcon: string?,
	SearchPlaceholder: string?,
	ShowSearch: boolean?,
	Search: SearchConfig?,
	ShowPresetPill: boolean?,
	PresetPrefix: string?,
	PresetLabel: string?,
	Lowercase: boolean?,
	Resizable: boolean?,
	AutoScale: boolean?,
	Scale: number?,
	TextScale: number?,
	TextSizes: TextSizeConfig?,
	FlipAnimation: boolean?,
	CustomCursor: (boolean | "Auto")?,
	InputMode: InputMode?,
	LongPressDuration: number?,
	TouchDragThreshold: number?,
	MobileToggle: (boolean | MobileToggleMode | MobileToggleConfig)?,
	ShowMinimizeButton: (boolean | "Auto")?,
	ShowCloseButton: (boolean | "Auto")?,
	ActionDock: (boolean | ActionDockMode | ActionDockConfig)?,
	LayoutMode: LayoutMode?,
	Density: DensityMode?,
	Responsive: ResponsiveConfig?,
	MaxNotifications: number?,
	NotificationPosition: NotificationPosition?,
}

export type KeybindListConfig = {
	Title: string?,
	Position: UDim2?,
	AutoHide: boolean?,
	Draggable: boolean?,
	Lowercase: boolean?,
	Width: number?,
	AutoWidth: boolean?,
	MaxWidth: number?,
	AccentColor: Color3?,
	ShowMode: boolean?,
	TextSize: number?,
	FontRole: FontRole?,
	KeycapTextSize: number?,
	ModeTextSize: number?,
	KeycapFontRole: FontRole?,
	ModeFontRole: FontRole?,
	HeaderTextSize: number?,
	HeaderAlignment: Enum.TextXAlignment?,
	CenterHeader: boolean?,
	OnPositionChanged: ((position: UDim2) -> ())?,
}

export type WatermarkConfig = {
	Text: string?,
	Icon: string?,
	IconColor: Color3?,
	ShowDot: boolean?,
	DotColor: Color3?,
	ShowTopLine: boolean?,
	AccentColor: Color3?,
	Position: UDim2?,
	Draggable: boolean?,
	Lowercase: boolean?,
	Width: number?,
	TextSize: number?,
	FontRole: FontRole?,
	TextAlignment: Enum.TextXAlignment?,
	CenterText: boolean?,
	OnPositionChanged: ((position: UDim2) -> ())?,
}

export type ToggleConfig = {
	Text: string,
	Default: boolean?,
	Tooltip: string?,
	Risky: boolean?,
	Ignore: boolean?,
	TextSize: number?,
	FontRole: FontRole?,
	Callback: ((value: boolean) -> ())?,
}

export type SliderConfig = {
	Text: string,
	Default: number,
	Min: number,
	Max: number,
	Rounding: number?,
	Prefix: string?,
	Suffix: string?,
	Compact: boolean?,
	HideMax: boolean?,
	Tooltip: string?,
	Ignore: boolean?,
	TextSize: number?,
	FontRole: FontRole?,
	Callback: ((value: number) -> ())?,
}

export type DropdownConfig = {
	Text: string?,
	Values: { string },
	Default: (string | number | { string } | { number } | { [string]: boolean })?,
	Multi: boolean?,
	AllowNull: boolean?,
	Compact: boolean?,
	Searchable: boolean?,
	FilterPlaceholder: string?,
	FilterTextSize: number?,
	FilterHeight: number?,
	MenuWidth: number?,
	MaxVisibleItems: number?,
	SpecialType: ("Player" | "Team")?,
	ExcludeLocalPlayer: boolean?,
	PreserveValueCase: boolean?,
	Tooltip: string?,
	Ignore: boolean?,
	TextSize: number?,
	FontRole: FontRole?,
	Callback: ((value: any) -> ())?,
}

export type InputConfig = {
	Text: string?,
	Default: string?,
	Placeholder: string?,
	Numeric: boolean?,
	Finished: boolean?,
	ClearOnFocus: boolean?,
	Tooltip: string?,
	Ignore: boolean?,
	TextSize: number?,
	FontRole: FontRole?,
	Callback: ((value: string) -> ())?,
}

export type KeyPickerConfig = {
	Text: string?,
	Default: string?,
	Mode: ("Always" | "Toggle" | "Hold" | "Keypress")?,
	Modes: { string }?,
	SyncToggleState: boolean?,
	PinToMobile: boolean?,
	NoUI: boolean?,
	Tooltip: string?,
	Ignore: boolean?,
	TextSize: number?,
	FontRole: FontRole?,
	Callback: ((active: boolean) -> ())?,
	ChangedCallback: ((key: Enum.KeyCode | Enum.UserInputType) -> ())?,
}

export type ColorPickerConfig = {
	Title: string?,
	Default: Color3,
	Transparency: number?,
	Tooltip: string?,
	Ignore: boolean?,
	TextSize: number?,
	FontRole: FontRole?,
	Callback: ((color: Color3, transparency: number) -> ())?,
}

export type LabelConfig = {
	Text: string,
	DoesWrap: boolean?,
	Tooltip: string?,
	TextSize: number?,
	FontRole: FontRole?,
}

export type DependencyRule = { any }

export type ButtonStyle = "Primary" | "Secondary" | "Accent" | "Success" | "Warning" | "Danger"

export type ButtonConfig = {
	Text: string,
	DoubleClick: boolean?,
	Risky: boolean?,
	Tooltip: string?,
	Style: ButtonStyle?,
	TextColor: Color3?,
	TextSize: number?,
	FontRole: FontRole?,
	Func: (() -> ())?,
}

export type SurfaceTokens = {
	WindowTransparency: number,
	SurfaceTransparency: number,
	BlurSize: number,
}

export type SurfaceConfig = {
	WindowTransparency: number?,
	SurfaceTransparency: number?,
	BlurSize: number?,
}

export type NotificationTone = "Info" | "Success" | "Warning" | "Danger"
export type FontRole = "Primary" | "PrimaryMedium" | "PrimaryBold" | "Mono"
export type TextRole = "Title" | "Header" | "Label" | "Control" | "Meta" | "Micro"

export type FontPackInput = {
	Primary: Font | Enum.Font,
	PrimaryMedium: (Font | Enum.Font)?,
	PrimaryBold: (Font | Enum.Font)?,
}

export type TextSizeMap = {
	Title: number,
	Header: number,
	Label: number,
	Control: number,
	Meta: number,
	Micro: number,
}

export type TextSizeConfig = {
	Title: number?,
	Header: number?,
	Label: number?,
	Control: number?,
	Meta: number?,
	Micro: number?,
}

export type SerializedColorValue = {
	Color: string,
	Transparency: number?,
}

export type SerializedKeyValue = {
	Key: string,
	Mode: string,
}

export type ConfigEntry = {
	type: string,
	idx: string,
	value: any?,
	text: any?,
	color: string?,
	transparency: number?,
	key: string?,
	mode: string?,
	pinned: boolean?,
}

export type ConfigPayload = {
	version: number,
	objects: { ConfigEntry },
	custom: { [string]: any }?,
}

export type CustomDataHandler = {
	get: () -> any,
	set: (value: any) -> (),
}

export type SaveManagerSettings = {
	Folder: string?,
	SubFolder: string?,
	AutoloadFile: string?,
	IgnoreIndexes: { string }?,
	IgnoreThemeSettings: boolean?,
}

export type ConfigLayoutItem = string | { string }

export type ConfigSectionConfig = {
	Folder: string?,
	SubFolder: string?,
	AutoloadFile: string?,
	IgnoreIndexes: { string }?,
	IgnoreThemeSettings: boolean?,
	Title: string?,
	Side: ("Left" | "Right" | number)?,
	Layout: { ConfigLayoutItem }?,
	ShowNameInput: boolean?,
	ShowConfigList: boolean?,
	ShowAutoload: boolean?,
	ShowCreate: boolean?,
	ShowLoad: boolean?,
	ShowOverwrite: boolean?,
	ShowDelete: boolean?,
	ShowRefresh: boolean?,
	ShowUnload: boolean?,
	NotifyOnAction: boolean?,
	ConfirmDelete: boolean?,
	ConfirmUnload: boolean?,
	Texts: { [string]: string }?,
	Styles: { [string]: ButtonStyle }?,
	NamePlaceholder: string?,
	AutoloadPrefix: string?,
	AutoloadNoneText: string?,
	Indexes: {
		NameInput: string?,
		ConfigList: string?,
	}?,
	OnSave: ((configName: string) -> ())?,
	OnLoad: ((configName: string) -> ())?,
	OnDelete: ((configName: string) -> ())?,
	OnAutoloadChange: ((configName: string?) -> ())?,
}

export type LoaderHandle = {
	ScreenGui: ScreenGui,
	IsActive: boolean,
	IsCompleted: boolean,
	IsFailed: boolean,
	SetTitle: (self: LoaderHandle, title: string) -> (),
	SetProgress: (self: LoaderHandle, progress: number, status: string?) -> (),
	SetStatus: (self: LoaderHandle, message: string) -> (),
	Step: (self: LoaderHandle, progress: number, status: string) -> (),
	AttachTask: (self: LoaderHandle, taskFn: (loader: LoaderHandle) -> ()) -> (),
	Finish: (self: LoaderHandle) -> (),
	Fail: (self: LoaderHandle, errorMessage: string) -> (),
	Wait: (self: LoaderHandle) -> (boolean, string?),
	Destroy: (self: LoaderHandle) -> (),
}

export type LoaderConfig = {
	Title: string?,
	CompleteTitle: string?,
	CompleteStatus: string?,
	InitialStatus: string?,
	StatusPrefix: string?,
	ShowCursor: boolean?,
	FaultTitle: string?,
	DismissText: string?,
	Logo: string?,
	LogoSize: (Vector2 | UDim2)?,
	TextScale: number?,
	TitleTextSize: number?,
	StatusTextSize: number?,
	Font: (Enum.Font | Font)?,
	TitleFont: (Enum.Font | Font)?,
	StatusMessages: { string }?,
	MinDuration: number?,
	HoldCompleteDuration: number?,
	ExitDuration: number?,
	AutoRevealWindow: boolean?,
	Parent: Instance?,
	Task: ((loader: LoaderHandle) -> ())?,
	OnComplete: (() -> ())?,
	OnError: ((errorMessage: string) -> ())?,
}

return {}
