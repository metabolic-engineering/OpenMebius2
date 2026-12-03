classdef SankeyPlot
    %SANKEYPLOT Draw weighted directed flows using native MATLAB graphics.
    %   chart = SankeyPlot(source, target, value) accepts node names (string
    %   or cellstr vectors) or positive integer node indices. For indices,
    %   NodeNames supplies optional labels, including isolated nodes.
    %   h = chart.plot(ax) draws into axes or UIAxes; chart.plot() creates
    %   a figure. Replotting replaces only the SankeyPlotGroup in that axes.
    %   h contains Group, Nodes, Links, Labels and ValueLabels handles.
    %   Links and ValueLabels follow input edge order; undrawn entries have
    %   placeholder handles (zero flows, or value labels when disabled).
    %
    %   Values must be finite and nonnegative. Parallel links are retained;
    %   zero links retain their nodes but do not affect the layout. Cycles
    %   and self-links are routed above the nodes. Node heights represent
    %   max(total inflow, total outflow); balance is not required.
    %
    %   layout() returns geometry without creating graphics. NodeWidth is
    %   in layer units (default 0.12); NodeGap is in normalized height units
    %   (default 0.08, reduced automatically for crowded layers).
    %   plot also accepts NodeColors (one RGB row or one per node),
    %   LinkAlpha (default 0.4), FontSize (default 11), and ShowValues
    %   (default false). ShowValues=true labels each nonzero flow using %g
    %   formatting, centered on its band or on the top of a return lane.
    %
    %   Example:
    %       chart = SankeyPlot(["A", "A", "B"], ["B", "C", "C"], [6, 4, 6]);
    %       chart.plot(ShowValues = true);

    properties (SetAccess = private)
        Sources (:, 1) double
        Targets (:, 1) double
        Values (:, 1) double
        NodeNames (:, 1) string
    end

    methods
        function obj = SankeyPlot(source, target, value, options)
            arguments
                source
                target
                value
                options.NodeNames = strings(0, 1)
            end

            if ~isnumeric(value) || ~isreal(value) || ...
                    (~isvector(value) && ~isempty(value)) || ...
                    any(~isfinite(value(:)) | value(:) < 0)
                error('OpenMebius2:SankeyPlot:InvalidValues', ...
                    'Values must be a finite, nonnegative numeric vector.');
            end
            if numel(source) ~= numel(target) || numel(source) ~= numel(value)
                error('OpenMebius2:SankeyPlot:SizeMismatch', ...
                    'Source, target and value must have the same number of elements.');
            end
            names = SankeyPlot.names(options.NodeNames);
            if numel(unique(names)) ~= numel(names)
                error('OpenMebius2:SankeyPlot:DuplicateNodeNames', ...
                    'NodeNames must be unique.');
            end
            if isnumeric(source) && isnumeric(target)
                SankeyPlot.validateIndices(source);
                SankeyPlot.validateIndices(target);
                nodeCount = max([double(source(:)); double(target(:)); 0]);
                if isempty(names)
                    names = string((1:nodeCount)');
                elseif nodeCount > numel(names)
                    error('OpenMebius2:SankeyPlot:UnknownNode', ...
                        'Every node index must refer to an entry in NodeNames.');
                end
                obj.Sources = full(double(source(:)));
                obj.Targets = full(double(target(:)));
            else
                source = SankeyPlot.names(source);
                target = SankeyPlot.names(target);
                if isempty(names)
                    names = unique([source; target], 'stable');
                end
                [foundSource, obj.Sources] = ismember(source, names);
                [foundTarget, obj.Targets] = ismember(target, names);
                if ~all(foundSource & foundTarget)
                    error('OpenMebius2:SankeyPlot:UnknownNode', ...
                        'Every endpoint must occur in NodeNames.');
                end
            end
            obj.NodeNames = names;
            obj.Values = full(double(value(:)));
        end

        function geometry = layout(obj, options)
            arguments
                obj
                options.NodeWidth (1, 1) double {mustBeFinite, mustBePositive, mustBeLessThan(options.NodeWidth, 1)} = 0.12
                options.NodeGap (1, 1) double {mustBeFinite, mustBeNonnegative, mustBeLessThan(options.NodeGap, 1)} = 0.08
            end

            n = numel(obj.NodeNames);
            m = numel(obj.Values);
            geometry = struct('NodePosition', zeros(n, 4), ...
                'Layer', zeros(n, 1), 'LinkWidth', zeros(m, 1), ...
                'SourceY', zeros(m, 1), 'TargetY', zeros(m, 1), ...
                'IsFeedback', false(m, 1), ...
                'LinkLabelPosition', zeros(m, 2), ...
                'LinkX', {cell(m, 1)}, 'LinkY', {cell(m, 1)});
            if n == 0
                return
            end

            active = obj.Values > 0;
            s = obj.Sources(active);
            t = obj.Targets(active);
            layer = SankeyPlot.layers(n, s, t);
            geometry.Layer = layer;
            % Normalize before summing to avoid overflow for large values.
            largest = max([obj.Values; 0]);
            if largest == 0
                largest = 1;
            end
            weight = obj.Values / largest;
            incoming = accumarray(obj.Targets, weight, [n, 1]);
            outgoing = accumarray(obj.Sources, weight, [n, 1]);
            capacity = max(incoming, outgoing);
            capacity(capacity == 0) = 0.05;
            % Reserve invisible slots for links that skip columns, so those
            % links cannot pass through an unrelated node in a middle layer.
            allLayers = layer;
            waypoints = cell(m, 1);
            for edge = find(active)'
                middle = (layer(obj.Sources(edge)) + 1:layer(obj.Targets(edge)) - 1)';
                waypoints{edge} = numel(allLayers) + (1:numel(middle));
                allLayers = [allLayers; middle]; %#ok<AGROW>
                capacity = [capacity; repmat(weight(edge), numel(middle), 1)]; %#ok<AGROW>
            end
            counts = accumarray(allLayers + 1, 1);
            gap = min(options.NodeGap, 0.8 / max(1, max(counts) - 1));
            totals = accumarray(allLayers + 1, capacity);
            scale = min((1 - (counts - 1) * gap) ./ totals);
            height = capacity * scale;
            positions = zeros(numel(allLayers), 4);
            for column = 0:max(layer)
                nodes = find(allLayers == column);
                y = (1 - sum(height(nodes)) - gap * (numel(nodes) - 1)) / 2;
                for node = nodes'
                    positions(node, :) = ...
                        [column, y, options.NodeWidth, height(node)];
                    y = y + height(node) + gap;
                end
            end
            geometry.NodePosition = positions(1:n, :);

            geometry.LinkWidth = weight * scale;
            sourceOffset = zeros(n, 1);
            targetOffset = zeros(n, 1);
            feedbackTop = 1 + gap;
            for edge = find(active)'
                source = obj.Sources(edge);
                target = obj.Targets(edge);
                width = geometry.LinkWidth(edge);
                x0 = geometry.NodePosition(source, 1) + options.NodeWidth;
                x1 = geometry.NodePosition(target, 1);
                y0 = geometry.NodePosition(source, 2) + sourceOffset(source);
                y1 = geometry.NodePosition(target, 2) + targetOffset(target);
                geometry.SourceY(edge) = y0;
                geometry.TargetY(edge) = y1;
                sourceOffset(source) = sourceOffset(source) + width;
                targetOffset(target) = targetOffset(target) + width;
                if layer(target) > layer(source)
                    [geometry.LinkX{edge}, geometry.LinkY{edge}, geometry.LinkLabelPosition(edge, :)] = ...
                        SankeyPlot.forwardRibbon(x0, x1, y0, y1, width, ...
                        positions(waypoints{edge}, :));
                else
                    geometry.IsFeedback(edge) = true;
                    radius = max(width, 0.08);
                    lane = feedbackTop + 2 * radius + width / 2;
                    geometry.LinkLabelPosition(edge, :) = [(x0 + x1) / 2, lane];
                    [geometry.LinkX{edge}, geometry.LinkY{edge}] = ...
                        SankeyPlot.feedbackRibbon(x0, x1, ...
                        y0 + width / 2, y1 + width / 2, width, radius, lane);
                    feedbackTop = lane + width / 2 + gap;
                end
            end
        end

        function handles = plot(obj, ax, options)
            arguments
                obj
                ax = []
                options.NodeWidth (1, 1) double {mustBeFinite, mustBePositive, mustBeLessThan(options.NodeWidth, 1)} = 0.12
                options.NodeGap (1, 1) double {mustBeFinite, mustBeNonnegative, mustBeLessThan(options.NodeGap, 1)} = 0.08
                options.NodeColors (:, 3) double {mustBeFinite, mustBeNonnegative, mustBeLessThanOrEqual(options.NodeColors, 1)} = zeros(0, 3)
                options.LinkAlpha (1, 1) double {mustBeFinite, mustBeNonnegative, mustBeLessThanOrEqual(options.LinkAlpha, 1)} = 0.4
                options.FontSize (1, 1) double {mustBeFinite, mustBePositive} = 11
                options.ShowValues (1, 1) logical = false
            end

            n = numel(obj.NodeNames);
            colors = options.NodeColors;
            if isempty(colors)
                colors = lines(n);
            elseif size(colors, 1) == 1
                colors = repmat(colors, n, 1);
            elseif size(colors, 1) ~= n
                error('OpenMebius2:SankeyPlot:ColorCountMismatch', ...
                    'NodeColors must have one RGB row or one row per node.');
            end
            geometry = obj.layout(NodeWidth = options.NodeWidth, NodeGap = options.NodeGap);
            if isempty(ax)
                ax = axes('Parent', figure('Name', 'Sankey diagram'));
            elseif ~isscalar(ax) || ~isgraphics(ax, 'axes') || ...
                    ~(isa(ax, 'matlab.graphics.axis.Axes') || isa(ax, 'matlab.ui.control.UIAxes'))
                error('OpenMebius2:SankeyPlot:InvalidAxes', ...
                    'The parent must be a valid Cartesian axes or UIAxes.');
            end
            previous = findall(ax, 'Type', 'hggroup', 'Tag', 'SankeyPlotGroup');
            group = hggroup('Parent', ax, 'Visible', 'off');
            handles = struct('Group', group, 'Nodes', gobjects(n, 1), ...
                'Links', gobjects(numel(obj.Values), 1), 'Labels', gobjects(n, 1), ...
                'ValueLabels', gobjects(numel(obj.Values), 1));
            try
                for edge = find(obj.Values > 0)'
                    handles.Links(edge) = patch('Parent', group, ...
                        'XData', geometry.LinkX{edge}, 'YData', geometry.LinkY{edge}, ...
                        'FaceColor', colors(obj.Sources(edge), :), ...
                        'FaceAlpha', options.LinkAlpha, 'EdgeColor', 'none', ...
                        'DisplayName', sprintf('%s -> %s: %g', ...
                        obj.NodeNames(obj.Sources(edge)), obj.NodeNames(obj.Targets(edge)), obj.Values(edge)), ...
                        'Tag', 'SankeyLink', 'UserData', edge);
                end
                for node = 1:n
                    p = geometry.NodePosition(node, :);
                    handles.Nodes(node) = patch('Parent', group, ...
                        'XData', p(1) + [0, p(3), p(3), 0], ...
                        'YData', p(2) + [0, 0, p(4), p(4)], ...
                        'FaceColor', colors(node, :), 'EdgeColor', 'none', ...
                        'Tag', 'SankeyNode', 'UserData', node);
                    x = p(1) + p(3) + 0.03;
                    alignment = 'left';
                    if geometry.Layer(node) == 0
                        x = p(1) - 0.03;
                        alignment = 'right';
                    end
                    handles.Labels(node) = text('Parent', group, ...
                        'Position', [x, p(2) + p(4) / 2, 0], 'String', obj.NodeNames(node), ...
                        'HorizontalAlignment', alignment, 'VerticalAlignment', 'middle', ...
                        'Interpreter', 'none', 'FontSize', options.FontSize, ...
                        'Color', ax.XColor, 'Tag', 'SankeyLabel');
                end
                if options.ShowValues
                    for edge = find(obj.Values > 0)'
                        handles.ValueLabels(edge) = text('Parent', group, ...
                            'Position', [geometry.LinkLabelPosition(edge, :), 0], ...
                            'String', sprintf('%g', obj.Values(edge)), ...
                            'HorizontalAlignment', 'center', 'VerticalAlignment', 'middle', ...
                            'Interpreter', 'none', 'FontSize', options.FontSize, ...
                            'Color', ax.XColor, 'BackgroundColor', ax.Color, 'Margin', 1, ...
                            'Tag', 'SankeyValueLabel', 'UserData', edge);
                    end
                end
                x = [0, 1, reshape(geometry.NodePosition(:, 1), 1, []) + options.NodeWidth, geometry.LinkX{:}];
                y = [0, 1, geometry.LinkY{:}];
                set(ax, 'XLim', [min(x) - 0.35, max(x) + 0.35], ...
                    'YLim', [min(y) - 0.08, max(y) + 0.08], ...
                    'XScale', 'linear', 'YScale', 'linear', 'XDir', 'normal', 'YDir', 'normal', ...
                    'DataAspectRatioMode', 'auto', 'PlotBoxAspectRatioMode', 'auto', ...
                    'View', [0, 90], 'Visible', 'off');
                delete(previous);
                set(group, 'Tag', 'SankeyPlotGroup', 'Visible', 'on');
            catch exception
                delete(group);
                rethrow(exception)
            end
        end
    end

    methods (Static, Access = private)
        function value = names(value)
            if ~(isstring(value) || iscellstr(value)) || ...
                    (~isvector(value) && ~isempty(value))
                error('OpenMebius2:SankeyPlot:InvalidNodeNames', ...
                    'Node names must be a string vector or a cell array of character vectors.');
            end
            value = string(value(:));
            if any(ismissing(value) | strlength(strtrim(value)) == 0)
                error('OpenMebius2:SankeyPlot:InvalidNodeNames', ...
                    'Node names must be nonempty and nonmissing.');
            end
        end

        function validateIndices(value)
            if ~isreal(value) || (~isvector(value) && ~isempty(value)) || ...
                    any(~isfinite(value(:)) | value(:) < 1 | value(:) ~= fix(value(:)))
                error('OpenMebius2:SankeyPlot:InvalidNodeIndices', ...
                    'Node indices must be finite positive integers.');
            end
        end

        function layer = layers(n, source, target)
            % Stable Kahn ordering. Break cycles at the first remaining node;
            % edges pointing backwards in the resulting order use return lanes.
            degree = accumarray(target, 1, [n, 1]);
            remaining = true(n, 1);
            order = zeros(n, 1);
            for index = 1:n
                node = find(remaining & degree == 0, 1);
                if isempty(node)
                    node = find(remaining, 1);
                end
                order(index) = node;
                remaining(node) = false;
                for successor = target(source == node)'
                    degree(successor) = degree(successor) - 1;
                end
            end
            rank = zeros(n, 1);
            rank(order) = 1:n;
            layer = zeros(n, 1);
            for node = order'
                successors = target(source == node);
                successors = successors(rank(successors) > rank(node));
                layer(successors) = max(layer(successors), layer(node) + 1);
            end
        end

        function [x, y] = feedbackRibbon(x0, x1, y0, y1, width, radius, lane)
            % Offset a rounded return path along its normals. The radius is
            % at least the ribbon width, keeping inner bends from folding.
            right = x0 + 2 * radius;
            left = x1 - 2 * radius;
            centers = [right - radius, y0 + radius; ...
                right - radius, lane - radius; ...
                left + radius, lane - radius; left + radius, y1 + radius];
            px = x0; py = y0; nx = 0; ny = 1;
            for corner = 1:4
                angle = linspace(-pi / 2 + (corner - 1) * pi / 2, ...
                    -pi / 2 + corner * pi / 2, 16);
                px = [px, centers(corner, 1) + radius * cos(angle)]; %#ok<AGROW>
                py = [py, centers(corner, 2) + radius * sin(angle)]; %#ok<AGROW>
                nx = [nx, -cos(angle)]; %#ok<AGROW>
                ny = [ny, -sin(angle)]; %#ok<AGROW>
            end
            px = [px, x1]; py = [py, y1];
            nx = [nx, 0]; ny = [ny, 1];
            x = [px + nx * width / 2, fliplr(px - nx * width / 2)];
            y = [py + ny * width / 2, fliplr(py - ny * width / 2)];
        end

        function [x, y, labelPosition] = forwardRibbon(x0, x1, y0, y1, width, waypoints)
            stops = [waypoints; x1, y1, 0, width];
            midpoint = (x0 + x1) / 2;
            x = []; y = [];
            u = linspace(0, 1, 40);
            blend = 3 * u.^2 - 2 * u.^3;
            for index = 1:size(stops, 1)
                stop = stops(index, :);
                x = [x, x0 + (stop(1) - x0) * u, stop(1) + stop(3)]; %#ok<AGROW>
                y = [y, y0 + (stop(2) - y0) * blend, stop(2)]; %#ok<AGROW>
                x0 = stop(1) + stop(3);
                y0 = stop(2);
            end
            % Interpolate on the actual path, including slots in skipped
            % columns, instead of averaging the two endpoint heights.
            [uniqueX, indices] = unique(x);
            labelPosition = [midpoint, interp1(uniqueX, y(indices), midpoint) + width / 2];
            x = [x, fliplr(x)];
            y = [y, fliplr(y + width)];
        end
    end
end
