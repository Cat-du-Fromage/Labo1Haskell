-- [Correctness and testing] [-0.1]
-- The game logic, the arguments and the random generator are
-- well tested in tests/Tests.hs (46 checks), but nothing automated covers the
-- rest: `handleKeys` and `mapKeysToDirection` are pure and carry rules (last
-- key wins, wasd and zqsd, pause on 'p') but live in this executable module,
-- which the test file cannot import; `Screen.renderGame` is pure and never
-- checked either (grid drawing, head and body characters, score line, status
-- messages); the exit codes of `main` are not checked. The game behaves
-- correctly when run by hand, so the penalty is small.

----------
-- Main.hs
-- Couche I/O
----------
module Main (main) where

import Control.Concurrent (threadDelay)
import Control.Exception (finally)
import Data.Maybe (mapMaybe)
import Data.Time.Clock.POSIX (getPOSIXTime)
import System.Environment (getArgs)
import System.Exit (exitFailure)
import System.IO (hIsTerminalDevice, hPutStr, hPutStrLn, stderr, stdin)

import Arguments
import Game
import Keyboard
import Screen
import Types

----------
-- Point d'entrée
----------

-- finally -> resetTerminal appelé même si le programme crash
-- https://hackage-content.haskell.org/package/base-4.22.0.0/docs/Control-Exception.html#v:finally
main :: IO()
main = do
    setupEncoding
    args <- getArgs
    case parseArgs args of
        Left err -> do
            hPutStrLn stderr ("Erreur : " ++ err)
            hPutStr stderr usage
            exitFailure
        Right Help -> putStr usage
        Right (Play config) -> do
            -- Sans vrai terminal (IDE, redirection), la lecture des touches planterait
            isTerminal <- hIsTerminalDevice stdin
            if isTerminal
                then finally (game config) resetTerminal
                else do
                    hPutStrLn stderr "Erreur : lance le jeu dans un vrai terminal (pas depuis un IDE ni avec une redirection)"
                    exitFailure
    where
        game config = do
            setupTerminal
            -- La seule source d'aléatoire : l'heure au lancement (en ms)
            time <- getPOSIXTime
            gameLoop (initState config (floor (time * 1000)))

----------------------------------------------------

--------
-- Boucle principale
--------

gameLoop :: GameState -> IO()
gameLoop state = do
    draw (renderGame state)
    case stateStatus state of
        GameOver -> replay state
        _ -> do
            threadDelay (1000000 `div` configSpeed (stateConfig state))
            keys <- readKeys
            if 'x' `elem` keys
                then return ()
                else gameLoop (step (handleKeys keys state))

-- Écran de fin
replay :: GameState -> IO()
replay state = do
    c <- readKey
    case c of
        'r' -> gameLoop (initState (stateConfig state) (stateSeed state))
        'x' -> return ()
        _ -> replay state

----------------------------------------------------

--------
-- Touches
--------

readKeys :: IO[Char]
readKeys = do
    -- On vide toutes les touches en attente sans jamais bloquer
    isReady <- keyReady
    if isReady then
        do
            c <- readKey
            more <- readKeys
            return (c:more)
    else
        return []

mapKeysToDirection :: Char -> Maybe Direction
mapKeysToDirection c
    -- gère les clavier wasd et zqsd
    | c `elem` "wz" = Just Up
    | c `elem` "d" = Just Right'
    | c `elem` "s" = Just Down
    | c `elem` "aq" = Just Left'
    | otherwise = Nothing

handleKeys :: [Char] -> GameState -> GameState
handleKeys keys state = applyPause (applyDirection state)
    where
        directions = mapMaybe mapKeysToDirection keys

        applyDirection s = case reverse directions of
            [] -> s
            (lastDirection : _) -> changeDirection lastDirection s

        applyPause s
            | 'p' `elem` keys = togglePause s
            | otherwise = s
