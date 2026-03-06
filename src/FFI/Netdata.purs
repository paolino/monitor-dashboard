module FFI.Netdata
  ( fetchCharts
  , fetchMetric
  ) where

import Prelude

import Data.Either (Either(..))
import Effect (Effect)
import Effect.Aff (Aff, makeAff, nonCanceler)
import Effect.Exception (Error)

foreign import fetchChartsImpl
  :: String
  -> (Error -> Effect Unit)
  -> (Array String -> Effect Unit)
  -> Effect Unit

foreign import fetchMetricImpl
  :: String
  -> String
  -> String
  -> Int
  -> (Error -> Effect Unit)
  -> (Array Number -> Effect Unit)
  -> Effect Unit

fetchCharts :: String -> Aff (Array String)
fetchCharts host = makeAff \cb -> do
  fetchChartsImpl host
    (\err -> cb (Left err))
    (\res -> cb (Right res))
  pure nonCanceler

fetchMetric
  :: String -> String -> String -> Int -> Aff (Array Number)
fetchMetric host container metric points =
  makeAff \cb -> do
    fetchMetricImpl host container metric points
      (\err -> cb (Left err))
      (\res -> cb (Right res))
    pure nonCanceler
