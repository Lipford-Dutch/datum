// The phone layout's one breakpoint (M14): below it the grid is a list of rows, the board shows one column at a time
// and the calendar a list by day. A touch screen is a phone up to 960px wide
// (a tablet in landscape, 1024px and wider, is not); with a mouse or a
// trackpad a narrow window keeps the grid until 600px, so it can stand
// beside another. The stylesheets repeat this in their @media rules.
export const PHONE = "(max-width: 600px), (max-width: 960px) and (pointer: coarse)"

// Where the sidebar sits behind a button, whatever points at it.
export const NARROW = "(max-width: 960px)"

export const narrow = () => window.matchMedia(NARROW)
export const phone = () => window.matchMedia(PHONE)
export const isPhone = () => phone().matches
