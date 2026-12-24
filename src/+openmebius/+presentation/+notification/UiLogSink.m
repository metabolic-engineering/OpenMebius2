classdef UiLogSink < handle
    % UILOGSINK Delivers typed notifications to the in-app log renderer.

    properties (Constant)
        Name = "ui-log"
    end

    properties (Access = private)
        Renderer (1, 1) function_handle = @(~) []
    end

    methods

        function obj = UiLogSink(renderer)

            arguments
                renderer (1, 1) function_handle
            end

            obj.Renderer = renderer;

        end % constructor

        function write(obj, message)

            arguments
                obj
                message (1, 1) openmebius.core.notification.Message
            end

            obj.Renderer(message);

        end % write

    end % methods

    methods (Static)

        function lines = formatLines(message)

            text = message.Text;
            if isfield(message.Context, "BatchID")
                text = openmebius.presentation.IdentifierFormatter ...
                    .short(message.Context.BatchID) + "  " + text;
            end

            lines = openmebius.infrastructure.logging.Logger ...
                .formatDatedLines(text, message.Level, Timestamp = message.Timestamp);

        end

    end

end % classdef
