module Main where

import Prelude

import Data.Array as Array
import Data.Either (Either(..))
import Data.Maybe (Maybe(..), fromMaybe)
import Data.String (Pattern(..), split)
import Data.Foldable (for_)
import Data.Int as Int
import Effect (Effect)
import Effect.Aff (Aff, Milliseconds(..), delay, try)
import Effect.Aff.Class (class MonadAff, liftAff)
import Effect.Class (liftEffect)
import Effect.Exception (message)
import FFI.ChartJs as ChartJs
import FFI.Netdata as Netdata
import Halogen as H
import Halogen.Aff as HA
import Halogen.HTML as HH
import Halogen.HTML.Events as HE
import Halogen.HTML.Properties as HP
import Halogen.VDom.Driver (runUI)

type ContainerMetrics =
  { cpu :: Array Number
  , mem :: Array Number
  , ioRead :: Array Number
  , ioWrite :: Array Number
  }

emptyMetrics :: ContainerMetrics
emptyMetrics =
  { cpu: [], mem: [], ioRead: [], ioWrite: [] }

type Container =
  { name :: String
  , metrics :: ContainerMetrics
  }

type State =
  { containers :: Array Container
  , host :: String
  , intervalSec :: Int
  , maxPoints :: Int
  , error :: Maybe String
  , polling :: Boolean
  }

data Action
  = Initialize
  | Poll
  | SetHost String
  | SetInterval String
  | SetMaxPoints String

type Slots :: forall k. Row k
type Slots = ()

component :: forall q i o m. MonadAff m => H.Component q i o m
component =
  H.mkComponent
    { initialState: const initialState
    , render
    , eval:
        H.mkEval
          H.defaultEval
            { handleAction = handleAction
            , initialize = Just Initialize
            }
    }

initialState :: State
initialState =
  { containers: []
  , host: "http://100.100.6.38:19999"
  , intervalSec: 10
  , maxPoints: 60
  , error: Nothing
  , polling: false
  }

render :: forall m. State -> H.ComponentHTML Action Slots m
render state =
  HH.div_
    [ renderHeader state
    , renderStatusBar state
    , case state.error of
        Just err -> renderError err
        Nothing -> HH.text ""
    , renderGrid state
    ]

renderHeader
  :: forall m. State -> H.ComponentHTML Action Slots m
renderHeader state =
  HH.div [ HP.class_ (HH.ClassName "header") ]
    [ HH.h1_ [ HH.text "Monitor Dashboard" ]
    , HH.div [ HP.class_ (HH.ClassName "controls") ]
        [ HH.label_
            [ HH.text "Host "
            , HH.input
                [ HP.value state.host
                , HP.type_ HP.InputText
                , HE.onValueInput SetHost
                ]
            ]
        , HH.label_
            [ HH.text "Interval "
            , HH.select
                [ HE.onValueChange SetInterval ]
                [ opt "5" "5s" (state.intervalSec == 5)
                , opt "10" "10s" (state.intervalSec == 10)
                , opt "30" "30s" (state.intervalSec == 30)
                ]
            ]
        , HH.label_
            [ HH.text "Points "
            , HH.select
                [ HE.onValueChange SetMaxPoints ]
                [ opt "30" "30" (state.maxPoints == 30)
                , opt "60" "60" (state.maxPoints == 60)
                , opt "120" "120" (state.maxPoints == 120)
                ]
            ]
        ]
    ]
  where
  opt val label sel =
    HH.option
      [ HP.value val, HP.selected sel ]
      [ HH.text label ]

renderStatusBar
  :: forall m. State -> H.ComponentHTML Action Slots m
renderStatusBar state =
  HH.div [ HP.class_ (HH.ClassName "status-bar") ]
    [ HH.span_
        [ HH.text $
            show (Array.length state.containers)
              <> " containers"
        ]
    ]

renderError
  :: forall m. String -> H.ComponentHTML Action Slots m
renderError err =
  HH.div [ HP.class_ (HH.ClassName "error-bar") ]
    [ HH.text err ]

renderGrid
  :: forall m. State -> H.ComponentHTML Action Slots m
renderGrid state =
  if Array.null state.containers then
    HH.div [ HP.class_ (HH.ClassName "loading") ]
      [ HH.text "Discovering containers..." ]
  else
    HH.div [ HP.class_ (HH.ClassName "grid") ]
      (map renderCard state.containers)

renderCard
  :: forall m. Container -> H.ComponentHTML Action Slots m
renderCard c =
  HH.div [ HP.class_ (HH.ClassName "card") ]
    [ HH.h2_ [ HH.text (cleanName c.name) ]
    , HH.div [ HP.class_ (HH.ClassName "charts") ]
        [ chartBox (c.name <> "-cpu") "CPU %"
        , chartBox (c.name <> "-mem") "Memory MB"
        , chartBox (c.name <> "-ioread") "Disk Read KB/s"
        , chartBox (c.name <> "-iowrite") "Disk Write KB/s"
        ]
    ]

chartBox
  :: forall m
   . String
  -> String
  -> H.ComponentHTML Action Slots m
chartBox canvasId label =
  HH.div [ HP.class_ (HH.ClassName "chart-box") ]
    [ HH.div [ HP.class_ (HH.ClassName "chart-label") ]
        [ HH.text label ]
    , HH.canvas [ HP.id canvasId ]
    ]

cleanName :: String -> String
cleanName name =
  let
    parts = split (Pattern "_") name
  in
    fromMaybe name (Array.last parts)

handleAction
  :: forall o m
   . MonadAff m
  => Action
  -> H.HalogenM State Action Slots o m Unit
handleAction = case _ of
  Initialize -> do
    discoverAndPoll
    startPolling

  Poll -> discoverAndPoll

  SetHost h -> do
    H.modify_ _ { host = h, containers = [], error = Nothing }
    discoverAndPoll

  SetInterval s -> do
    let i = fromMaybe 10 (Int.fromString s)
    H.modify_ _ { intervalSec = i }

  SetMaxPoints s -> do
    let p = fromMaybe 60 (Int.fromString s)
    H.modify_ _ { maxPoints = p }

discoverAndPoll
  :: forall o m
   . MonadAff m
  => H.HalogenM State Action Slots o m Unit
discoverAndPoll = do
  state <- H.get
  result <- liftAff $ try (Netdata.fetchCharts state.host)
  case result of
    Left err ->
      H.modify_ _ { error = Just (message err) }
    Right names -> do
      oldContainers <- H.gets _.containers
      let
        containers = map
          ( \name ->
              let
                existing = Array.find
                  (\c -> c.name == name)
                  oldContainers
              in
                case existing of
                  Just c -> c
                  Nothing -> { name, metrics: emptyMetrics }
          )
          names
      H.modify_ _
        { containers = containers, error = Nothing }
      pollMetrics
      initCharts

pollMetrics
  :: forall o m
   . MonadAff m
  => H.HalogenM State Action Slots o m Unit
pollMetrics = do
  state <- H.get
  for_ state.containers \c -> do
    cpu <- liftAff $
      safeMetric state.host c.name "cpu" state.maxPoints
    mem <- liftAff $
      safeMetric state.host c.name "mem" state.maxPoints
    ioRead <- liftAff $
      safeMetric state.host c.name "io" state.maxPoints
    let
      newMetrics =
        { cpu
        , mem
        , ioRead
        , ioWrite: []
        }
    H.modify_ \s -> s
      { containers = map
          ( \ct ->
              if ct.name == c.name then
                ct { metrics = newMetrics }
              else ct
          )
          s.containers
      }
    liftEffect do
      ChartJs.updateChart (c.name <> "-cpu") cpu
      ChartJs.updateChart (c.name <> "-mem") mem
      ChartJs.updateChart (c.name <> "-ioread") ioRead

safeMetric
  :: String -> String -> String -> Int -> Aff (Array Number)
safeMetric host container metric points = do
  result <- try
    (Netdata.fetchMetric host container metric points)
  case result of
    Left _ -> pure []
    Right vs -> pure vs

initCharts
  :: forall o m
   . MonadAff m
  => H.HalogenM State Action Slots o m Unit
initCharts = do
  liftAff $ delay (Milliseconds 50.0)
  state <- H.get
  for_ state.containers \c -> liftEffect do
    ChartJs.createChart (c.name <> "-cpu") "CPU %" "#e94560"
    ChartJs.createChart (c.name <> "-mem") "Memory MB" "#4ecca3"
    ChartJs.createChart
      (c.name <> "-ioread")
      "Read KB/s"
      "#3498db"
    ChartJs.createChart
      (c.name <> "-iowrite")
      "Write KB/s"
      "#e67e22"
    ChartJs.updateChart (c.name <> "-cpu") c.metrics.cpu
    ChartJs.updateChart (c.name <> "-mem") c.metrics.mem
    ChartJs.updateChart
      (c.name <> "-ioread")
      c.metrics.ioRead
    ChartJs.updateChart
      (c.name <> "-iowrite")
      c.metrics.ioWrite

startPolling
  :: forall o m
   . MonadAff m
  => H.HalogenM State Action Slots o m Unit
startPolling = do
  state <- H.get
  when (not state.polling) do
    H.modify_ _ { polling = true }
    pollLoop

pollLoop
  :: forall o m
   . MonadAff m
  => H.HalogenM State Action Slots o m Unit
pollLoop = do
  state <- H.get
  let ms = Milliseconds (Int.toNumber state.intervalSec * 1000.0)
  liftAff $ delay ms
  handleAction Poll
  pollLoop

main :: Effect Unit
main = HA.runHalogenAff do
  body <- HA.awaitBody
  runUI component unit body
