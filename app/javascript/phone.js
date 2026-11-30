// The phone layout's one breakpoint (M14), by width alone: below it the
// sidebar sits behind a button, the grid is a list of rows, the board shows
// one column at a time and the calendar a list by day. A tablet in landscape
// (1024px and wider) is above it. The stylesheets repeat the number in their
// @media rules: (max-width: 960px).
export const PHONE = "(max-width: 960px)"

export const phone = () => window.matchMedia(PHONE)
export const isPhone = () => phone().matches
