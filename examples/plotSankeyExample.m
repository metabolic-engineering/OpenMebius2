function [chart, handles] = plotSankeyExample()
%PLOTSANKEYEXAMPLE Illustrative flows, including a recycling loop.
% Add src and examples to the MATLAB path, then call plotSankeyExample.
% These values illustrate the renderer; they are not an MFA result.

source = ["Feed", "Feed", "Pool A", "Pool A", "Pool B", "Pool B"];
target = ["Pool A", "Waste", "Pool B", "Product", "Pool A", "Product"];
value = [10, 2, 7, 5, 2, 5];
chart = SankeyPlot(source, target, value, ...
    NodeNames = ["Feed", "Pool A", "Pool B", "Product", "Waste"]);
fig = figure('Name', 'Sankey example', 'Color', 'white', ...
    'Position', [100, 100, 1100, 650]);
ax = axes('Parent', fig, 'XColor', [0.15, 0.15, 0.15]);
handles = chart.plot(ax, ShowValues = true, NodeColors = ...
    [0, 0.45, 0.70; 0, 0.62, 0.45; 0.90, 0.62, 0; ...
    0.80, 0.47, 0.65; 0.55, 0.55, 0.55]);
end
