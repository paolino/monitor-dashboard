module FFI.ChartJs
  ( createChart
  , updateChart
  ) where

import Prelude

import Effect (Effect)

foreign import createChartImpl
  :: String -> String -> String -> Effect Unit

foreign import updateChartImpl
  :: String -> Array Number -> Effect Unit

createChart :: String -> String -> String -> Effect Unit
createChart = createChartImpl

updateChart :: String -> Array Number -> Effect Unit
updateChart = updateChartImpl
