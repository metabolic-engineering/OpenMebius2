classdef SankeyPlotTest < matlab.unittest.TestCase
    methods (TestMethodSetup)
        function addPaths(testCase)
            root = fileparts(fileparts(mfilename('fullpath')));
            testCase.applyFixture(matlab.unittest.fixtures.PathFixture(fullfile(root, 'src')));
        end
    end

    methods (Test)
        function acceptsNamedAndIndexedFlows(testCase)
            named = SankeyPlot({'A', 'A', 'B'}, {'B', 'C', 'C'}, [6, 4, 6]);
            indexed = SankeyPlot([1; 1; 2], [2; 3; 3], [6; 4; 6], ...
                NodeNames = ["A", "B", "C"]);
            testCase.verifyEqual(named.NodeNames, ["A"; "B"; "C"]);
            testCase.verifyEqual(named.Sources, indexed.Sources);
            testCase.verifyEqual(named.Targets, indexed.Targets);
            testCase.verifyEqual(named.Values, indexed.Values);
            automatic = SankeyPlot(1, 3, 2);
            testCase.verifyEqual(automatic.NodeNames, ["1"; "2"; "3"]);
        end

        function preservesFlowRatiosAndNodeCapacity(testCase)
            chart = SankeyPlot([1, 1, 2], [2, 3, 3], [6, 4, 6]);
            g = chart.layout();
            testCase.verifyEqual(g.LinkWidth(1) / g.LinkWidth(2), 1.5, 'AbsTol', 1e-12);
            testCase.verifyEqual(g.NodePosition(1, 4), sum(g.LinkWidth(1:2)), 'AbsTol', 1e-12);
            testCase.verifyEqual(g.NodePosition(2, 4), g.LinkWidth(1), 'AbsTol', 1e-12);
            testCase.verifyEqual(g.NodePosition(3, 4), sum(g.LinkWidth(2:3)), 'AbsTol', 1e-12);
            for edge = 1:3
                testCase.verifyEqual(g.LinkX{edge}(1), ...
                    sum(g.NodePosition(chart.Sources(edge), [1, 3])), 'AbsTol', 1e-12);
                testCase.verifyEqual(g.LinkY{edge}(end) - g.LinkY{edge}(1), ...
                    g.LinkWidth(edge), 'AbsTol', 1e-12);
            end
        end

        function laysOutUnsortedDagWithoutFeedback(testCase)
            chart = SankeyPlot([3, 4, 3, 1], [1, 1, 2, 2], [2, 1, 1, 3]);
            g = chart.layout();
            testCase.verifyGreaterThan(g.Layer(chart.Targets), g.Layer(chart.Sources));
            testCase.verifyFalse(any(g.IsFeedback));
            testCase.verifyEqual(g.Layer(2), 2);
            for layer = unique(g.Layer)'
                p = g.NodePosition(g.Layer == layer, :);
                if size(p, 1) > 1
                    testCase.verifyGreaterThan(p(2:end, 2), p(1:end - 1, 2) + p(1:end - 1, 4));
                end
            end
        end

        function handlesCyclesSelfLinksAndParallelLinks(testCase)
            chart = SankeyPlot([1, 1, 2, 2], [2, 2, 1, 2], [2, 3, 4, 1]);
            g = chart.layout();
            testCase.verifyEqual(g.IsFeedback, [false; false; true; true]);
            testCase.verifyGreaterThan(g.SourceY(2), g.SourceY(1));
            testCase.verifyGreaterThan(g.TargetY(2), g.TargetY(1));
            testCase.verifyGreaterThan(max(g.LinkY{3}), 1);
            testCase.verifyGreaterThan(max(g.LinkY{4}), max(g.LinkY{3}));
            for edge = 3:4
                x = g.LinkX{edge}; y = g.LinkY{edge};
                half = numel(x) / 2;
                testCase.verifyTrue(all(isfinite([x, y])));
                testCase.verifyEqual(x(1), sum(g.NodePosition(chart.Sources(edge), [1, 3])), 'AbsTol', 1e-12);
                testCase.verifyEqual(x(half), g.NodePosition(chart.Targets(edge), 1), 'AbsTol', 1e-12);
                testCase.verifyEqual(y(1) - y(end), g.LinkWidth(edge), 'AbsTol', 1e-12);
                testCase.verifyEqual(y(half) - y(half + 1), g.LinkWidth(edge), 'AbsTol', 1e-12);
            end
            ax = testCase.makeAxes();
            h = chart.plot(ax, ShowValues = true);
            testCase.verifyTrue(all(isgraphics(h.Links, 'patch')));
            testCase.verifyTrue(all(isgraphics(h.ValueLabels, 'text')));
            for edge = 1:4
                p = h.ValueLabels(edge).Position;
                testCase.verifyEqual(str2double(h.ValueLabels(edge).String), chart.Values(edge));
                testCase.verifyTrue(inpolygon(p(1), p(2), g.LinkX{edge}, g.LinkY{edge}));
                if g.IsFeedback(edge)
                    testCase.verifyGreaterThan(p(2), 1);
                end
            end
        end

        function longLinksAvoidIntermediateNodes(testCase)
            chart = SankeyPlot([1, 1, 2, 3], [2, 4, 3, 4], [6, 4, 6, 6]);
            g = chart.layout();
            x = g.LinkX{2}; y = g.LinkY{2};
            for node = [2, 3]
                p = g.NodePosition(node, :);
                inColumn = x >= p(1) & x <= p(1) + p(3);
                testCase.verifyTrue(any(inColumn));
                testCase.verifyGreaterThan(min(y(inColumn)), p(2) + p(4));
            end
            testCase.verifyEqual(g.LinkWidth(1) / g.LinkWidth(2), 1.5, 'AbsTol', 1e-12);
            ax = testCase.makeAxes();
            h = chart.plot(ax, ShowValues = true);
            p = h.ValueLabels(2).Position;
            testCase.verifyTrue(inpolygon(p(1), p(2), x, y));
        end

        function keepsEmptyZeroAndIsolatedNodesFinite(testCase)
            ax = testCase.makeAxes();
            empty = SankeyPlot([], [], []);
            h = empty.plot(ax, ShowValues = true);
            testCase.verifyEmpty(h.Nodes);
            testCase.verifyEmpty(h.Links);
            testCase.verifyEmpty(h.ValueLabels);
            chart = SankeyPlot([1, 2], [2, 1], [0, 0], ...
                NodeNames = ["A", "B", "Isolated"]);
            g = chart.layout();
            testCase.verifyTrue(all(isfinite(g.NodePosition), 'all'));
            testCase.verifyEqual(g.Layer, zeros(3, 1));
            testCase.verifyFalse(any(g.IsFeedback));
            h = chart.plot(ax, ShowValues = true);
            testCase.verifyNumElements(h.Nodes, 3);
            testCase.verifyFalse(any(isgraphics(h.Links)));
            testCase.verifyFalse(any(isgraphics(h.ValueLabels)));
            isolated = SankeyPlot([], [], [], NodeNames = "Only node");
            h = isolated.plot(ax);
            testCase.verifyNumElements(h.Nodes, 1);
        end

        function scalesLargeTinyAndCrowdedFlows(testCase)
            huge = SankeyPlot([1, 1], [2, 3], [realmax, realmax / 2]);
            tiny = SankeyPlot([1, 1], [2, 3], [realmin, realmin / 2]);
            a = huge.layout(); b = tiny.layout();
            testCase.verifyEqual(a.LinkWidth, b.LinkWidth, 'AbsTol', 1e-12);
            testCase.verifyTrue(all(isfinite(a.NodePosition), 'all'));
            crowded = SankeyPlot(ones(1, 50), 2:51, ones(1, 50));
            g = crowded.layout(NodeGap = 0.2);
            p = g.NodePosition(2:end, :);
            testCase.verifyGreaterThan(p(2:end, 2), p(1:end - 1, 2) + p(1:end - 1, 4));
            testCase.verifyLessThanOrEqual(max(p(:, 2) + p(:, 4)), 1 + 1e-12);
        end

        function redrawPreservesUnrelatedGraphicsAndHoldState(testCase)
            ax = testCase.makeAxes();
            unrelated = line(ax, [0, 1], [0, 1]);
            chart = SankeyPlot("A_label", "B", 3);
            originalNextPlot = ax.NextPlot;
            first = chart.plot(ax, NodeColors = [1, 0, 0], LinkAlpha = 0.25, ...
                FontSize = 13, ShowValues = true);
            testCase.verifyEqual(first.Nodes(1).FaceColor, [1, 0, 0]);
            testCase.verifyEqual(first.Links(1).FaceAlpha, 0.25);
            testCase.verifyEqual(first.Labels(1).Interpreter, 'none');
            testCase.verifyEqual(first.Labels(1).FontSize, 13);
            testCase.verifyEqual(string(first.Labels(1).String), "A_label");
            testCase.verifyEqual(first.ValueLabels(1).FontSize, 13);
            second = chart.plot(ax);
            testCase.verifyFalse(isgraphics(first.Group));
            testCase.verifyTrue(isgraphics(second.Group));
            testCase.verifyTrue(isgraphics(unrelated));
            testCase.verifyEqual(ax.NextPlot, originalNextPlot);
            testCase.verifyFalse(isgraphics(first.ValueLabels(1)));
            testCase.verifyFalse(any(isgraphics(second.ValueLabels)));
            testCase.verifyEmpty(findall(ax, 'Tag', 'SankeyValueLabel'));
            testCase.verifyNumElements(findall(ax, 'Tag', 'SankeyPlotGroup'), 1);
            hold(ax, 'on');
            chart.plot(ax);
            testCase.verifyTrue(ishold(ax));
        end

        function supportsUIAxes(testCase)
            fig = uifigure('Visible', 'off');
            testCase.addTeardown(@() close(fig));
            ax = uiaxes(fig);
            chart = SankeyPlot([1, 1, 2], [2, 3, 3], [3.25, 2.5, 0]);
            colors = [1, 0, 0; 0, 1, 0; 0, 0, 1];
            h = chart.plot(ax, NodeColors = colors, ShowValues = true);
            testCase.verifyEqual(h.Group.Parent, ax);
            testCase.verifyEqual(h.Nodes(3).FaceColor, colors(3, :));
            testCase.verifyEqual(h.Links(2).FaceColor, colors(1, :));
            testCase.verifyEqual(string(h.ValueLabels(1).String), "3.25");
            testCase.verifyEqual(string(h.ValueLabels(2).String), "2.5");
            testCase.verifyFalse(isgraphics(h.ValueLabels(3)));
        end

        function rejectsInvalidData(testCase)
            for value = {[-1, 2], [NaN, 1], [Inf, 1], [1i, 1], [1, 2; 3, 4]}
                testCase.verifyError(@() SankeyPlot([1, 1], [2, 3], value{1}), ...
                    'OpenMebius2:SankeyPlot:InvalidValues');
            end
            testCase.verifyError(@() SankeyPlot([1, 2], 3, 1), 'OpenMebius2:SankeyPlot:SizeMismatch');
            for source = {0, -1, 1.5, NaN, Inf, 1i}
                testCase.verifyError(@() SankeyPlot(source{1}, 2, 1), ...
                    'OpenMebius2:SankeyPlot:InvalidNodeIndices');
            end
            testCase.verifyError(@() SankeyPlot(1, 2, 1, NodeNames = "A"), ...
                'OpenMebius2:SankeyPlot:UnknownNode');
            testCase.verifyError(@() SankeyPlot("A", "B", 1, NodeNames = "A"), ...
                'OpenMebius2:SankeyPlot:UnknownNode');
            testCase.verifyError(@() SankeyPlot(1, 2, 1, NodeNames = ["A", "A"]), ...
                'OpenMebius2:SankeyPlot:DuplicateNodeNames');
            testCase.verifyError(@() SankeyPlot("", "B", 1), ...
                'OpenMebius2:SankeyPlot:InvalidNodeNames');
            testCase.verifyError(@() SankeyPlot(string(missing), "B", 1), ...
                'OpenMebius2:SankeyPlot:InvalidNodeNames');
            testCase.verifyError(@() SankeyPlot(1, "B", 1), ...
                'OpenMebius2:SankeyPlot:InvalidNodeNames');
        end

        function rejectsInvalidPlotWithoutDeletingPreviousDiagram(testCase)
            ax = testCase.makeAxes();
            chart = SankeyPlot(1, 2, 1);
            h = chart.plot(ax);
            testCase.verifyError(@() chart.plot(ax, NodeColors = zeros(3, 3)), ...
                'OpenMebius2:SankeyPlot:ColorCountMismatch');
            testCase.verifyTrue(isgraphics(h.Group));
            testCase.verifyError(@() chart.plot(ax.Parent), 'OpenMebius2:SankeyPlot:InvalidAxes');
            testCase.verifyTrue(isgraphics(h.Group));
        end
    end

    methods (Access = private)
        function ax = makeAxes(testCase)
            fig = figure('Visible', 'off');
            testCase.addTeardown(@() close(fig));
            ax = axes('Parent', fig);
        end
    end
end
